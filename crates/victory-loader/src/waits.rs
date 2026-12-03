//! What everything is doing while one kernel call takes long:
//! `VICTORY_MAP_WATCH=<file>`. The caller notes the call it makes with
//! [`watched`]; a thread of ours looks at them every millisecond and, when one
//! has been in for [`LONG`], writes what the system says of every thread
//! (state and wait reason, without stopping any) and the stacks of those of
//! this process that run or wait in the kernel for something of its own (a
//! push lock, a page, a resource). Every [`REST`] it writes the same with no
//! long call under way (kind `calm`), to compare. At the end of each minute
//! it writes how long the calls took, by kind.
//!
//! The file: `D <kind> <count below each of [`STEPS`], the last over all> <ms>`;
//! `C <number> <unix ms> <call> <thread> <us in> <still in after the look: 0 or 1>`,
//! then for it `T <number> <own call: 0 or 1> <thread> <state> <reason> <name>`
//! (a thread of ours), `S <number> <thread> <us to read it> <frames>` and
//! `P <number> <process> <threads running> <threads ready>`.

use std::collections::HashMap;
use std::ffi::c_void;
use std::io::Write;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering::Relaxed};
use std::time::{Duration, Instant};

use windows_sys::Win32::Foundation::CloseHandle;
use windows_sys::Win32::System::Threading::{
    GetCurrentProcessId, GetCurrentThreadId, OpenThread, THREAD_GET_CONTEXT, THREAD_QUERY_INFORMATION, THREAD_SUSPEND_RESUME,
};

use crate::crash::locate;
use crate::stacks::{frames_of, name_of};

const LONG: Duration = Duration::from_micros(2000);
/// No closer together than this, so that the looking itself costs little.
const APART: Duration = Duration::from_millis(150);
const REST: Duration = Duration::from_secs(3);
/// The most threads whose stacks one look reads, and the most looks.
const STACKS: usize = 20;
const LOOKS: u64 = 4000;
/// The upper ends of the distribution's steps, microseconds.
const STEPS: [u64; 7] = [20, 100, 500, 2_000, 5_000, 20_000, u64::MAX];

/// The calls under way: when each began ([`ticks`]; 0: none) and whose.
static UNDER_WAY: [(AtomicU64, AtomicU32, AtomicU32); 24] =
    [const { (AtomicU64::new(0), AtomicU32::new(0), AtomicU32::new(0)) }; 24];
pub const KINDS: [&str; 4] = ["unmap", "split", "map", "commit"];
static SPREAD: [[AtomicU64; STEPS.len() + 1]; KINDS.len()] =
    [const { [const { AtomicU64::new(0) }; STEPS.len() + 1] }; KINDS.len()];

/// Nanoseconds since the first asking, never 0.
fn ticks() -> u64 {
    static START: OnceLock<Instant> = OnceLock::new();
    START.get_or_init(Instant::now).elapsed().as_nanos() as u64 + 1
}

fn file() -> Option<&'static std::path::PathBuf> {
    static FILE: OnceLock<Option<std::path::PathBuf>> = OnceLock::new();
    FILE.get_or_init(|| {
        let file = std::path::PathBuf::from(std::env::var_os("VICTORY_MAP_WATCH").filter(|v| !v.is_empty())?);
        let to = file.clone();
        std::thread::Builder::new().name("victory-map-watch".into()).spawn(move || watch(&to)).ok()?;
        Some(file)
    })
    .as_ref()
}

/// Whether it was asked for (the watching thread is started at the first
/// asking).
pub fn watching() -> bool {
    file().is_some()
}

/// Runs `f`, a kernel call of kind `kind` (of [`KINDS`]), watched.
pub fn watched<T>(kind: usize, f: impl FnOnce() -> T) -> T {
    if !watching() {
        return f();
    }
    let began = ticks();
    // SAFETY: a plain query.
    let me = unsafe { GetCurrentThreadId() };
    let slot = UNDER_WAY.iter().find(|s| s.0.compare_exchange(0, began, Relaxed, Relaxed).is_ok());
    if let Some(s) = slot {
        s.1.store(me, Relaxed);
        s.2.store(kind as u32, Relaxed);
    }
    let done = f();
    if let Some(s) = slot {
        s.0.store(0, Relaxed);
    }
    let ns = ticks() - began;
    let spread = &SPREAD[kind.min(KINDS.len() - 1)];
    let step = STEPS.iter().position(|&most| ns / 1000 < most).unwrap_or(STEPS.len() - 1);
    spread[step].fetch_add(1, Relaxed);
    spread[STEPS.len()].fetch_add(ns, Relaxed);
    done
}

#[link(name = "ntdll")]
unsafe extern "system" {
    fn NtQuerySystemInformation(class: i32, out: *mut c_void, len: u32, returned: *mut u32) -> i32;
}

/// `SystemProcessInformation`.
const PROCESSES: i32 = 5;

/// A thread as the system shows it: its id, state and wait reason.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Seen {
    id: u32,
    state: u32,
    reason: u32,
}

impl Seen {
    /// Running, or about to (ready, standby, deferred ready).
    fn runs(self) -> bool {
        matches!(self.state, 1 | 2 | 3 | 7)
    }

    /// Waits in the kernel for something of the kernel's own: not for an
    /// event or a sleep it asked for, a queue, a message or an address.
    fn held(self) -> bool {
        self.state == 5 && !matches!(self.reason, 4 | 5 | 6 | 11 | 12 | 13 | 15 | 16 | 17 | 21 | 22 | 37 | 40)
    }
}

/// The threads of this process, and of every process that runs something
/// its name and how many run and are ready.
struct Look {
    ours: Vec<Seen>,
    others: Vec<(String, u32, u32)>,
}

/// `buffer` is kept between looks; `None`: the system refused.
fn look(buffer: &mut Vec<u64>) -> Option<Look> {
    loop {
        let mut needed = 0u32;
        let len = (buffer.len() * 8) as u32;
        // SAFETY: the buffer is that long and aligned.
        let status = unsafe { NtQuerySystemInformation(PROCESSES, buffer.as_mut_ptr().cast(), len, &mut needed) };
        match status {
            0 => break,
            // STATUS_INFO_LENGTH_MISMATCH
            s if s as u32 == 0xC000_0004 && buffer.len() < (64 << 20) / 8 => {
                buffer.resize((needed as usize / 8 + (64 << 10)).max(buffer.len() * 2), 0);
            }
            _ => return None,
        }
    }
    // SAFETY: a plain query.
    let own = unsafe { GetCurrentProcessId() } as u64;
    let base = buffer.as_ptr() as usize;
    let end = base + buffer.len() * 8;
    let mut out = Look { ours: Vec::new(), others: Vec::new() };
    let mut at = base;
    // SAFETY: the system's own list within the buffer: each entry names the
    // next, its threads lie behind it, its name in the buffer too.
    unsafe {
        let u32_at = |a: usize| (a as *const u32).read_unaligned();
        let u64_at = |a: usize| (a as *const u64).read_unaligned();
        loop {
            if at + 0x100 > end {
                break;
            }
            let (next, count, pid) = (u32_at(at), u32_at(at + 4) as usize, u64_at(at + 0x50));
            let (mut running, mut ready) = (0, 0);
            for i in 0..count {
                let t = at + 0x100 + i * 0x50;
                if t + 0x50 > end {
                    break;
                }
                let seen = Seen { id: u64_at(t + 0x30) as u32, state: u32_at(t + 0x44), reason: u32_at(t + 0x48) };
                running += u32::from(seen.state == 2);
                ready += u32::from(matches!(seen.state, 1 | 3 | 7));
                if pid == own {
                    out.ours.push(seen);
                }
            }
            // (Process 0 is the idle threads, always running.)
            if pid != 0 && running + ready > 0 {
                let (bytes, text) = ((u32_at(at + 0x38) & 0xffff) as usize, u64_at(at + 0x40) as usize);
                let name = if text >= base && text + bytes <= end {
                    String::from_utf16_lossy(std::slice::from_raw_parts(text as *const u16, bytes / 2))
                } else {
                    format!("{pid}")
                };
                out.others.push((name, running, ready));
            }
            if next == 0 {
                break;
            }
            at += next as usize;
        }
    }
    Some(out)
}

fn watch(file: &std::path::Path) {
    let Ok(out) = std::fs::File::create(file) else {
        eprintln!("VIctory: {} cannot be written", file.display());
        return;
    };
    let mut out = std::io::BufWriter::new(out);
    // SAFETY: a plain query.
    let me = unsafe { GetCurrentThreadId() };
    let mut buffer = vec![0u64; (4 << 20) / 8];
    let mut names: HashMap<u32, String> = HashMap::new();
    let (mut last, mut rested, mut spread) = (Instant::now(), Instant::now(), Instant::now());
    let mut looks = 0u64;
    loop {
        std::thread::sleep(Duration::from_millis(1));
        if spread.elapsed() > Duration::from_secs(60) {
            spread = Instant::now();
            let _ = write_spread(&mut out);
        }
        if looks >= LOOKS || last.elapsed() < APART {
            continue;
        }
        let now = ticks();
        // The longest under way.
        let long = UNDER_WAY
            .iter()
            .enumerate()
            .map(|(i, s)| (i, s.0.load(Relaxed)))
            .filter(|s| s.1 != 0)
            .min_by_key(|s| s.1)
            .filter(|s| now.saturating_sub(s.1) > LONG.as_nanos() as u64);
        if long.is_none() && rested.elapsed() < REST {
            continue;
        }
        let Some(seen) = look(&mut buffer) else {
            return;
        };
        last = Instant::now();
        let (call, thread, us, still) = match long {
            Some((i, began)) => {
                let s = &UNDER_WAY[i];
                (
                    KINDS[(s.2.load(Relaxed) as usize).min(KINDS.len() - 1)],
                    s.1.load(Relaxed),
                    (now - began) / 1000,
                    s.0.load(Relaxed) == began,
                )
            }
            None => {
                rested = last;
                ("calm", 0, 0, false)
            }
        };
        // A call that ended before the look: nothing to see.
        if long.is_some() && !still {
            continue;
        }
        looks += 1;
        let inside: Vec<u32> = UNDER_WAY.iter().filter(|s| s.0.load(Relaxed) != 0).map(|s| s.1.load(Relaxed)).collect();
        let unix = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |t| t.as_millis());
        let _ = writeln!(out, "C\t{looks}\t{unix}\t{call}\t{thread}\t{us}\t{}", u8::from(still));
        for (name, running, ready) in &seen.others {
            let _ = writeln!(out, "P\t{looks}\t{name}\t{running}\t{ready}");
        }
        let mut read = 0;
        // Those held first, then those that run.
        let mut of_note: Vec<Seen> =
            seen.ours.iter().copied().filter(|t| t.id != me && (t.held() || t.runs() || t.id == thread)).collect();
        of_note.sort_by_key(|t| (t.id != thread, !t.held()));
        for t in of_note {
            // SAFETY: opens a thread of our own process; closed below.
            let handle = unsafe { OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_INFORMATION, 0, t.id) };
            if handle.is_null() {
                continue;
            }
            let name = names.entry(t.id).or_insert_with(|| name_of(handle));
            let _ = writeln!(out, "T\t{looks}\t{}\t{}\t{}\t{}\t{name}", u8::from(inside.contains(&t.id)), t.id, t.state, t.reason);
            if read < STACKS {
                read += 1;
                let began = ticks();
                let (frames, _) = frames_of(handle);
                let us = (ticks() - began) / 1000;
                let text: Vec<String> = frames.iter().take(14).map(|&f| locate(f as usize)).collect();
                let _ = writeln!(out, "S\t{looks}\t{}\t{us}\t{}", t.id, text.join(";"));
            }
            // SAFETY: opened above.
            unsafe { CloseHandle(handle) };
        }
        let _ = out.flush();
    }
}

fn write_spread(out: &mut impl Write) -> std::io::Result<()> {
    for (kind, spread) in KINDS.iter().zip(&SPREAD) {
        let n: Vec<String> = spread[..STEPS.len()].iter().map(|n| n.swap(0, Relaxed).to_string()).collect();
        writeln!(out, "D\t{kind}\t{}\t{}", n.join("\t"), spread[STEPS.len()].swap(0, Relaxed) / 1_000_000)?;
    }
    out.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The system's list holds this process's threads, with states it has:
    /// this one runs, one that sleeps does not.
    #[test]
    fn the_threads_of_this_process_are_seen() {
        let (tx, rx) = std::sync::mpsc::channel();
        let sleeper = std::thread::spawn(move || {
            // SAFETY: a plain query.
            tx.send(unsafe { GetCurrentThreadId() }).unwrap();
            std::thread::sleep(Duration::from_millis(400));
        });
        let id = rx.recv().unwrap();
        std::thread::sleep(Duration::from_millis(50));
        // A small buffer first: it grows.
        let mut buffer = vec![0u64; 16];
        let seen = look(&mut buffer).expect("the system answers");
        // SAFETY: a plain query.
        let me = unsafe { GetCurrentThreadId() };
        assert!(seen.ours.iter().any(|t| t.id == me && t.state == 2), "{:?}", seen.ours);
        let other = seen.ours.iter().find(|t| t.id == id).expect("the sleeper");
        assert!(!other.runs() && !other.held(), "{other:?}");
        assert!(seen.others.iter().any(|p| p.1 > 0));
        sleeper.join().unwrap();
    }

    /// A call that takes long is written down with its thread and stack.
    #[test]
    fn a_long_call_is_written_down() {
        let file = std::env::temp_dir().join(format!("victory-map-watch-{}.log", std::process::id()));
        // SAFETY: no other test reads this variable.
        unsafe { std::env::set_var("VICTORY_MAP_WATCH", &file) };
        for _ in 0..3 {
            assert_eq!(
                watched(2, || {
                    std::thread::sleep(Duration::from_millis(250));
                    7
                }),
                7
            );
        }
        std::thread::sleep(Duration::from_millis(300));
        let text = std::fs::read_to_string(&file).unwrap();
        // SAFETY: a plain query.
        let me = unsafe { GetCurrentThreadId() };
        assert!(text.lines().any(|l| l.starts_with("C\t") && l.contains("\tmap\t") && l.contains(&format!("\t{me}\t"))), "{text}");
        assert!(text.lines().any(|l| l.starts_with("S\t") && l.contains(&format!("\t{me}\t")) && l.contains("ntdll")), "{text}");
        let _ = std::fs::remove_file(&file);
    }
}
