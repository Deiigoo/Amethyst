# Amethyst launcher: a window to start the emulator with the options of amethyst-play.ps1.
# Open it with a double click on Amethyst.cmd (in the emulator's folder).
# The window follows Windows' display language: Spanish for Spanish, English otherwise.
#   -SelfTest   checks how the commands are built, without opening anything
param([switch]$SelfTest)

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$play = Join-Path $PSScriptRoot 'amethyst-play.ps1'
$dataDir = Join-Path $env:LOCALAPPDATA 'victory'
$configFile = Join-Path $dataDir 'amethyst-launcher.json'
$spanish = (Get-UICulture).TwoLetterISOLanguageName -eq 'es'
# The text in the window's language.
function L([string]$en, [string]$es) { if ($spanish) { $es } else { $en } }

# Recommended options. Everything experimental starts off.
$defaults = [ordered]@{
    Exe = ''; Build = 'diag'; Ports = $false; Safe = $false; Console = 'series-x'; Output = ''
    Fsr = ''; RayTracing = $false; LowVram = $false; Vram = '85'; Adapter = ''
    Panel = $true; Evict = $true; Filler = $true; ListTrim = $true; NoReuse = $true; CardSmall = $false; SectionSplit = $true
    Ring = $false; Borderless = $false; FrameGen = $false; FrameGenVersion = '3'; Hudless = $true
    WideSpin = $false; PipelineWait = $false; PickedWrites = $false; PreludePool = $false; Extra = ''
}

function ConvertTo-Literal([string]$text) { "'" + $text.Replace("'", "''") + "'" }

# The NAME=value lines of the "Other settings" box. Returns the table; throws if one is wrong.
function Read-Extra([string]$text) {
    $table = [ordered]@{}
    foreach ($line in ($text -split "\r?\n")) {
        $line = $line.Trim()
        if (-not $line) { continue }
        if ($line -cnotmatch '^(VICTORY_[A-Z0-9_]+)\s*=\s*(.+)$') {
            throw (L "This line is not valid: $line`n`nEach one must look like VICTORY_SOMETHING=value." "Esta línea no es válida: $line`n`nCada una debe ser como VICTORY_ALGO=valor.")
        }
        $table[$Matches[1]] = $Matches[2].Trim()
    }
    $table
}

# The PowerShell command for what is picked in the window.
# $warm: '' (play), 'used' (what earlier runs used) or 'all' (everything).
function Get-PlayCommand($o, [string]$warm) {
    $parts = @('&', (ConvertTo-Literal $play))
    if ($warm) { $parts += $(if ($warm -eq 'all') { '-WarmAll' } else { '-Warm' }) } else { $parts += @('-Exe', (ConvertTo-Literal $o.Exe)) }
    if ($o.Build -ne 'diag') { $parts += @('-Build', $o.Build) }
    if ($o.Safe) { $parts += '-Safe' } elseif ($o.Ports) { $parts += '-Ports' }
    $seriesS = $o.Console -eq 'series-s'
    if ($seriesS) { $parts += @('-Console', 'series-s') }
    if ($o.Fsr -and -not $seriesS) { $parts += @('-Fsr4K', $o.Fsr) }
    elseif (-not $seriesS -and $o.Output) { $parts += @('-Output', $o.Output) }
    if ($o.RayTracing) { $parts += '-RayTracing' }
    if ($o.LowVram) { $parts += '-LowVram' }
    if ($o.Adapter) { $parts += @('-Adapter', (ConvertTo-Literal $o.Adapter)) }
    if (-not $o.Panel) { $parts += '-NoPanel' }
    $more = [ordered]@{}
    if ($o.Vram -ne '85') { $more.VICTORY_VRAM_PERCENT = $o.Vram }
    if (-not $o.Evict) { $more.VICTORY_PLACED_EVICT = '0' }
    if (-not $o.Filler) { $more.VICTORY_PLACED_FILLER = '1' }
    if (-not $o.ListTrim) { $more.VICTORY_LIST_TRIM = '0' }
    if (-not $o.NoReuse) { $more.VICTORY_NO_REUSE = '0' }
    if ($o.CardSmall) { $more.VICTORY_CARD_BUFFERS_MIN_MB = '1' }
    if (-not $o.SectionSplit) { $more.VICTORY_SECTION_MB = '0' }
    if ($o.WideSpin) { $more.VICTORY_WIDE_SPIN = '200' }
    if ($o.PipelineWait) { $more.VICTORY_PIPELINE_WAIT_MS = '50' }
    if ($o.PickedWrites) { $more.VICTORY_PICKED_WRITES = '2' }
    if ($o.FrameGen -and $o.Fsr -and -not $seriesS) {
        $more.VICTORY_FSR_FRAMEGEN = '1'
        if ($o.FrameGenVersion -eq '4') { $more.VICTORY_FRAMEGEN_VERSION = '4' }
        if (-not $o.Hudless) { $more.VICTORY_FRAMEGEN_HUDLESS = '0' }
    }
    if ($o.Borderless) { $more.VICTORY_BORDERLESS = '1' }
    if ($o.Ring) { $more.VICTORY_TITLE_RING_PAGES = '64'; $more.VICTORY_TITLE_CBV_ALIGN = '256' }
    if ($o.PreludePool) { $more.VICTORY_PRELUDE_POOL = '1' }
    $extra = Read-Extra $o.Extra
    foreach ($k in $extra.Keys) { $more[$k] = $extra[$k] }
    if ($more.Count) {
        $parts += @('-More', ('@{' + (($more.Keys | ForEach-Object { "$_=" + (ConvertTo-Literal $more[$_]) }) -join '; ') + '}'))
    }
    $parts -join ' '
}

function Read-Config {
    $o = [ordered]@{}
    foreach ($k in $defaults.Keys) { $o[$k] = $defaults[$k] }
    if (Test-Path $configFile) {
        try {
            $saved = Get-Content $configFile -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($k in $defaults.Keys) {
                $v = $saved.$k
                if ($null -ne $v -and $v.GetType() -eq $defaults[$k].GetType()) { $o[$k] = $v }
            }
        } catch { }
    }
    $o
}

function Save-Config($o) {
    New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
    $o | ConvertTo-Json | Set-Content $configFile -Encoding UTF8
    $script:known = [ordered]@{}; foreach ($k in $o.Keys) { $script:known[$k] = $o[$k] }
    $script:stamp = Get-ConfigStamp
}

# Time and size of the settings file, to know whether something changed it outside the launcher.
function Get-ConfigStamp {
    $f = Get-Item -LiteralPath $configFile -ErrorAction SilentlyContinue
    if ($f) { "$($f.LastWriteTimeUtc.Ticks)/$($f.Length)" } else { '' }
}
# When the file changed on disk since it was last read or saved, bring into the window only the
# settings that changed in it; what was changed in the window and not in the file stays.
function Sync-Config {
    $now = Get-ConfigStamp
    if ($null -ne $script:known -and $now -eq $script:stamp) { return }
    $disk = Read-Config
    if ($null -eq $script:known) { Set-Options $disk }
    else {
        $o = Get-Options
        $changed = $false
        foreach ($k in $defaults.Keys) { if ($disk[$k] -ne $script:known[$k]) { $o[$k] = $disk[$k]; $changed = $true } }
        if ($changed) { Set-Options $o }
    }
    $script:known = $disk
    $script:stamp = $now
}

# FSR 4 needs AMD's DLLs: their folder, from victory.toml or the environment.
function Test-Fsr {
    if ($env:VICTORY_FIDELITYFX_DIR) { return $true }
    $toml = Join-Path $root 'victory.toml'
    (Test-Path $toml) -and [bool](Select-String -Path $toml -Pattern '^\s*fidelityfx_dir\s*=' -Quiet)
}

function Get-EmulatorPath([string]$build) {
    Join-Path $root $(switch ($build) { 'release' { 'target\release\victory.exe' } 'native' { 'target-native\diag\victory.exe' } default { 'target\diag\victory.exe' } })
}

if ($SelfTest) {
    $script:bad = 0
    function Check($name, $got, $want) {
        if ($got -ceq $want) { "ok    $name" } else { $script:bad++; "FAIL  $name`n  got:  $got`n  want: $want" }
    }
    function With($changes) {
        $o = [ordered]@{}
        foreach ($k in $defaults.Keys) { $o[$k] = $defaults[$k] }
        $o.Exe = "C:\j's\a b.exe"
        foreach ($k in $changes.Keys) { $o[$k] = $changes[$k] }
        $o
    }
    $p = "& " + (ConvertTo-Literal $play)
    $e = "-Exe 'C:\j''s\a b.exe'"
    Check 'defaults' (Get-PlayCommand (With @{}) '') "$p $e"
    Check 'warm used' (Get-PlayCommand (With @{}) 'used') "$p -Warm"
    Check 'warm all, native build, ports' (Get-PlayCommand (With @{ Build = 'native'; Ports = $true }) 'all') "$p -WarmAll -Build native -Ports"
    Check 'safe wins over ports' (Get-PlayCommand (With @{ Safe = $true; Ports = $true }) '') "$p $e -Safe"
    Check 'series s: no output, no fsr' (Get-PlayCommand (With @{ Console = 'series-s'; Output = '1920x1080'; Fsr = 'quality' }) '') "$p $e -Console series-s"
    Check 'fsr wins over output' (Get-PlayCommand (With @{ Fsr = 'balanced'; Output = '1920x1080' }) '') "$p $e -Fsr4K balanced"
    Check 'output, rt, low vram, adapter' (Get-PlayCommand (With @{ Output = '2560x1440'; RayTracing = $true; LowVram = $true; Adapter = 'RX 9070' }) '') "$p $e -Output 2560x1440 -RayTracing -LowVram -Adapter 'RX 9070'"
    Check 'fixes off' (Get-PlayCommand (With @{ Panel = $false; Evict = $false; Filler = $false; ListTrim = $false; NoReuse = $false; SectionSplit = $false }) '') "$p $e -NoPanel -More @{VICTORY_PLACED_EVICT='0'; VICTORY_PLACED_FILLER='1'; VICTORY_LIST_TRIM='0'; VICTORY_NO_REUSE='0'; VICTORY_SECTION_MB='0'}"
    Check 'frame generation fsr 4, hudless' (Get-PlayCommand (With @{ Fsr = 'quality'; FrameGen = $true; FrameGenVersion = '4'; Hudless = $false }) '') "$p $e -Fsr4K quality -More @{VICTORY_FSR_FRAMEGEN='1'; VICTORY_FRAMEGEN_VERSION='4'; VICTORY_FRAMEGEN_HUDLESS='0'}"
    Check 'no frame generation without fsr' (Get-PlayCommand (With @{ FrameGen = $true }) '') "$p $e"
    Check 'borderless, ring' (Get-PlayCommand (With @{ Borderless = $true; Ring = $true }) '') "$p $e -More @{VICTORY_BORDERLESS='1'; VICTORY_TITLE_RING_PAGES='64'; VICTORY_TITLE_CBV_ALIGN='256'}"
    Check 'other settings' (Get-PlayCommand (With @{ Extra = "VICTORY_AMBIENT=0.6`r`n`r`n VICTORY_X = it's " }) '') "$p $e -More @{VICTORY_AMBIENT='0.6'; VICTORY_X='it''s'}"
    foreach ($wrong in 'PATH=x', 'VICTORY_A', "VICTORY_A'}; calc; @{B=1") {
        $threw = $false
        try { $null = Read-Extra $wrong } catch { $threw = $true }
        Check "rejects $wrong" $threw $true
    }
    # Each command must be valid PowerShell, with parameters amethyst-play.ps1 has.
    $known = (Get-Command $play).Parameters.Keys
    foreach ($o in (With @{}), (With @{ Output = '1280x720'; Extra = 'VICTORY_A=1'; Adapter = 'x' }), (With @{ Console = 'series-s'; Safe = $true; Build = 'release' })) {
        $t = $null; $err = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-PlayCommand $o ''), [ref]$t, [ref]$err)
        $used = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandParameterAst] }, $true) | ForEach-Object { $_.ParameterName }
        Check 'runs' ($err.Count -eq 0 -and -not ($used | Where-Object { $_ -notin $known })) $true
    }
    if ($script:bad) { "$script:bad failed"; exit 1 }
    'all good'
    exit 0
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -Namespace Amethyst -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr w, int a, ref int v, int n);
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
# With an id of its own, the taskbar shows the launcher's icon and not PowerShell's.
[void][Amethyst.Dwm]::SetCurrentProcessExplicitAppUserModelID('Amethyst.Launcher')

# Colours and shapes of the whole window.
$styles = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <SolidColorBrush x:Key="Back" Color="#14161B"/>
  <SolidColorBrush x:Key="Side" Color="#0F1115"/>
  <SolidColorBrush x:Key="Card" Color="#1D2027"/>
  <SolidColorBrush x:Key="CardOver" Color="#22262E"/>
  <SolidColorBrush x:Key="Line" Color="#2C313B"/>
  <SolidColorBrush x:Key="Field" Color="#15181E"/>
  <SolidColorBrush x:Key="Text" Color="#ECEFF4"/>
  <SolidColorBrush x:Key="Soft" Color="#A0A8B7"/>
  <SolidColorBrush x:Key="Accent" Color="#A78BFA"/>
  <SolidColorBrush x:Key="AccentOver" Color="#C4B5FD"/>
  <SolidColorBrush x:Key="OnAccent" Color="#1A0F33"/>
  <SolidColorBrush x:Key="Bad" Color="#FB7185"/>

  <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate>
    <Rectangle Margin="-3" RadiusX="9" RadiusY="9" StrokeThickness="2" Stroke="{StaticResource Accent}"/>
  </ControlTemplate></Setter.Value></Setter></Style>

  <Style TargetType="ToolTip">
    <Setter Property="Background" Value="{StaticResource Line}"/><Setter Property="Foreground" Value="{StaticResource Text}"/>
    <Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="10,6"/><Setter Property="MaxWidth" Value="320"/>
    <Setter Property="ContentTemplate"><Setter.Value><DataTemplate><TextBlock Text="{Binding}" TextWrapping="Wrap"/></DataTemplate></Setter.Value></Setter>
  </Style>

  <Style x:Key="Button" TargetType="Button">
    <Setter Property="Foreground" Value="{StaticResource Text}"/><Setter Property="Background" Value="{StaticResource CardOver}"/>
    <Setter Property="BorderBrush" Value="{StaticResource Line}"/><Setter Property="Padding" Value="14,8"/><Setter Property="Cursor" Value="Hand"/>
    <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="8" Padding="{TemplateBinding Padding}">
        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="False"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource Line}"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Link" TargetType="Button">
    <Setter Property="Foreground" Value="{StaticResource Accent}"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Border Background="Transparent"><ContentPresenter/></Border>
      <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="{StaticResource AccentOver}"/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Play" TargetType="Button">
    <Setter Property="Foreground" Value="{StaticResource OnAccent}"/><Setter Property="FontSize" Value="17"/><Setter Property="FontWeight" Value="SemiBold"/>
    <Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Border x:Name="b" Background="{StaticResource Accent}" CornerRadius="10" Padding="34,12">
        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource AccentOver}"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="{StaticResource Line}"/><Setter Property="Foreground" Value="{StaticResource Soft}"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>

  <Style x:Key="Switch" TargetType="CheckBox">
    <Setter Property="Cursor" Value="Hand"/><Setter Property="VerticalAlignment" Value="Center"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
      <Border x:Name="t" Width="44" Height="24" CornerRadius="12" Background="{StaticResource Line}">
        <Ellipse x:Name="k" Width="18" Height="18" Fill="{StaticResource Soft}" HorizontalAlignment="Left" Margin="3,0"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsChecked" Value="True">
          <Setter TargetName="t" Property="Background" Value="{StaticResource Accent}"/>
          <Setter TargetName="k" Property="Fill" Value="{StaticResource OnAccent}"/>
          <Setter TargetName="k" Property="HorizontalAlignment" Value="Right"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter TargetName="t" Property="Opacity" Value="0.35"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>

  <Style x:Key="Input" TargetType="TextBox">
    <Setter Property="Background" Value="{StaticResource Field}"/><Setter Property="Foreground" Value="{StaticResource Text}"/>
    <Setter Property="CaretBrush" Value="{StaticResource Accent}"/><Setter Property="SelectionBrush" Value="{StaticResource Accent}"/>
    <Setter Property="BorderBrush" Value="{StaticResource Line}"/><Setter Property="Padding" Value="10,8"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
      <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="8">
        <ScrollViewer x:Name="PART_ContentHost"/>
      </Border>
      <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Accent}"/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>

  <Style x:Key="ChoiceItem" TargetType="ComboBoxItem">
    <Setter Property="Foreground" Value="{StaticResource Text}"/><Setter Property="Padding" Value="10,7"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem">
      <Border x:Name="b" Background="Transparent" CornerRadius="6" Padding="{TemplateBinding Padding}"><ContentPresenter/></Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsSelected" Value="True"><Setter Property="Foreground" Value="{StaticResource Accent}"/></Trigger>
        <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource Line}"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Choice" TargetType="ComboBox">
    <Setter Property="Foreground" Value="{StaticResource Text}"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
    <Setter Property="ItemContainerStyle" Value="{StaticResource ChoiceItem}"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox">
      <Grid x:Name="g">
        <ToggleButton Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
          <ToggleButton.Template><ControlTemplate TargetType="ToggleButton">
            <Border x:Name="b" Background="{StaticResource Field}" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="8">
              <Path Data="M0,0 L5,5 L10,0" Stroke="{StaticResource Soft}" StrokeThickness="1.6" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,14,0"/>
            </Border>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Soft}"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></ToggleButton.Template>
        </ToggleButton>
        <ContentPresenter Content="{TemplateBinding SelectionBoxItem}" Margin="12,8,36,8" VerticalAlignment="Center" IsHitTestVisible="False"/>
        <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False">
          <Border MinWidth="{TemplateBinding ActualWidth}" Background="{StaticResource Card}" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="8" Padding="4" Margin="0,4,0,0">
            <StackPanel IsItemsHost="True"/>
          </Border>
        </Popup>
      </Grid>
      <ControlTemplate.Triggers><Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.4"/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>

  <Style x:Key="Tab" TargetType="ListBoxItem">
    <Setter Property="Foreground" Value="{StaticResource Soft}"/><Setter Property="FontSize" Value="14"/><Setter Property="Cursor" Value="Hand"/>
    <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/><Setter Property="Margin" Value="0,2"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
      <Border x:Name="b" Background="Transparent" CornerRadius="8" Padding="12,10"><StackPanel Orientation="Horizontal">
        <Border x:Name="m" Width="3" Height="16" CornerRadius="2" Background="Transparent" Margin="0,0,10,0"/>
        <ContentPresenter VerticalAlignment="Center"/>
      </StackPanel></Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource Card}"/></Trigger>
        <Trigger Property="IsSelected" Value="True">
          <Setter TargetName="b" Property="Background" Value="{StaticResource Card}"/><Setter TargetName="m" Property="Background" Value="{StaticResource Accent}"/>
          <Setter Property="Foreground" Value="{StaticResource Text}"/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>

  <Style TargetType="ScrollBar">
    <Setter Property="Width" Value="10"/><Setter Property="Background" Value="Transparent"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
      <Track x:Name="PART_Track" IsDirectionReversed="True">
        <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb">
          <Border x:Name="b" Background="{StaticResource Line}" CornerRadius="3" Margin="2,0"/>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource Soft}"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
      </Track>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
</ResourceDictionary>
'@

$layout = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Amethyst" Width="1040" Height="760" MinWidth="820" MinHeight="560" WindowStartupLocation="CenterScreen"
        Background="#14161B" FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Grid x:Name="Root">
    <Grid.ColumnDefinitions><ColumnDefinition Width="220"/><ColumnDefinition/></Grid.ColumnDefinitions>
    <Grid.RowDefinitions><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <Border Grid.RowSpan="2" Background="#0F1115">
      <DockPanel Margin="16,24,16,16">
        <StackPanel DockPanel.Dock="Top" Margin="8,0,0,22">
          <TextBlock Text="Amethyst" FontSize="26" FontWeight="SemiBold" Foreground="#ECEFF4"/>
          <TextBlock x:Name="Subtitle" FontSize="12" Foreground="#A0A8B7" Margin="0,2,0,0"/>
        </StackPanel>
        <StackPanel x:Name="Links" DockPanel.Dock="Bottom"/>
        <ListBox x:Name="Tabs" Background="Transparent" BorderThickness="0" Padding="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
      </DockPanel>
    </Border>
    <Grid x:Name="Pages" Grid.Column="1"/>
    <Border Grid.Column="1" Grid.Row="1" Background="#0F1115" BorderBrush="#2C313B" BorderThickness="0,1,0,0" Padding="28,16">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <StackPanel VerticalAlignment="Center" Margin="0,0,20,0">
          <TextBlock x:Name="Status" TextWrapping="Wrap" Foreground="#A0A8B7"/>
          <Button x:Name="More" HorizontalAlignment="Left" FontSize="12" Margin="0,4,0,0"/>
          <TextBox x:Name="Preview" Visibility="Collapsed" IsReadOnly="True" TextWrapping="Wrap" MaxHeight="90" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12" Margin="0,8,0,0"/>
        </StackPanel>
        <Button x:Name="Start" Grid.Column="1" VerticalAlignment="Center"/>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$res = [Windows.Markup.XamlReader]::Parse($styles)
$window = [Windows.Markup.XamlReader]::Parse($layout)
$window.Resources.MergedDictionaries.Add($res)
$icon = Join-Path $PSScriptRoot 'amethyst.ico'
if (Test-Path -LiteralPath $icon) { $window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$icon) }
$find = { param($name) $window.FindName($name) }
$tabs = & $find 'Tabs'; $pages = & $find 'Pages'; $links = & $find 'Links'
$status = & $find 'Status'; $preview = & $find 'Preview'; $start = & $find 'Start'
(& $find 'Subtitle').Text = L 'A VIctory fork' 'Un fork de VIctory'
$start.Style = $res['Play']
$start.Content = L 'Play' 'Jugar'
$preview.Style = $res['Input']
$more = & $find 'More'
$more.Style = $res['Link']
$more.Content = L 'Show the command' 'Ver el comando'
$more.Add_Click({
    $open = $preview.Visibility -ne 'Visible'
    $preview.Visibility = if ($open) { 'Visible' } else { 'Collapsed' }
    $this.Content = if ($open) { L 'Hide the command' 'Ocultar el comando' } else { L 'Show the command' 'Ver el comando' }
})
$tabs.ItemContainerStyle = $res['Tab']
$ui = @{}

function New-Text([string]$text, [double]$size, $brush, [string]$weight = 'Normal', [string]$margin = '0') {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $text; $t.FontSize = $size; $t.Foreground = $res[$brush]; $t.FontWeight = $weight
    $t.TextWrapping = 'Wrap'; $t.Margin = $margin
    $t
}
# A page: its name in the bar on the left, and its cards.
function Add-Page([string]$name, [string]$about) {
    $item = New-Object Windows.Controls.ListBoxItem
    $item.Content = $name
    [void]$tabs.Items.Add($item)
    $scroll = New-Object Windows.Controls.ScrollViewer
    $scroll.VerticalScrollBarVisibility = 'Auto'
    $script:cards = New-Object Windows.Controls.StackPanel
    $script:cards.Margin = '28,24,28,24'
    $script:cards.MaxWidth = 820
    $script:cards.HorizontalAlignment = 'Stretch'
    [void]$script:cards.Children.Add((New-Text $name 24 'Text' 'SemiBold'))
    [void]$script:cards.Children.Add((New-Text $about 13 'Soft' 'Normal' '0,4,0,14'))
    $scroll.Content = $script:cards
    $scroll.Visibility = 'Collapsed'
    [void]$pages.Children.Add($scroll)
}
# A heading inside a page, above its cards.
function Add-Section([string]$name) {
    [void]$script:cards.Children.Add((New-Text $name 16 'Accent' 'SemiBold' '2,12,0,10'))
}
function Add-Card($content) {
    $card = New-Object Windows.Controls.Border
    $card.Background = $res['Card']; $card.BorderBrush = $res['Line']; $card.BorderThickness = 1
    $card.CornerRadius = 12; $card.Padding = '18,14'; $card.Margin = '0,0,0,10'
    $card.Child = $content
    [void]$script:cards.Children.Add($card)
    $card
}
function Add-Check([string]$key, [string]$text, [string]$help) {
    $grid = New-Object Windows.Controls.Grid
    $left = New-Object Windows.Controls.ColumnDefinition
    $right = New-Object Windows.Controls.ColumnDefinition
    $right.Width = [Windows.GridLength]::Auto
    $grid.ColumnDefinitions.Add($left); $grid.ColumnDefinitions.Add($right)
    $words = New-Object Windows.Controls.StackPanel
    $words.Margin = '0,0,24,0'
    [void]$words.Children.Add((New-Text $text 14.5 'Text' 'SemiBold'))
    [void]$words.Children.Add((New-Text $help 12.5 'Soft' 'Normal' '0,4,0,0'))
    $box = New-Object Windows.Controls.CheckBox
    $box.Style = $res['Switch']
    [Windows.Automation.AutomationProperties]::SetName($box, $text)
    [Windows.Controls.Grid]::SetColumn($box, 1)
    [void]$grid.Children.Add($words); [void]$grid.Children.Add($box)
    $card = Add-Card $grid
    # The whole card can be clicked, not only the switch.
    $card.Cursor = 'Hand'
    $card.Tag = $box
    $card.Add_MouseEnter({ $this.Background = $res['CardOver'] })
    $card.Add_MouseLeave({ $this.Background = $res['Card'] })
    $card.Add_MouseLeftButtonUp({ if ($this.Tag.IsEnabled) { $this.Tag.IsChecked = -not $this.Tag.IsChecked } })
    $box.Add_Checked({ Update-Window })
    $box.Add_Unchecked({ Update-Window })
    $ui[$key] = $box
}
function Add-Choice([string]$key, [string]$text, $choices, [string]$help) {
    $stack = New-Object Windows.Controls.StackPanel
    [void]$stack.Children.Add((New-Text $text 14.5 'Text' 'SemiBold'))
    [void]$stack.Children.Add((New-Text $help 12.5 'Soft' 'Normal' '0,4,0,10'))
    $box = New-Object Windows.Controls.ComboBox
    $box.Style = $res['Choice']
    $box.MaxWidth = 420
    $box.HorizontalAlignment = 'Left'
    $box.Width = 420
    [Windows.Automation.AutomationProperties]::SetName($box, $text)
    foreach ($k in $choices.Keys) {
        $item = New-Object Windows.Controls.ComboBoxItem
        $item.Content = $choices[$k]; $item.Tag = $k
        [void]$box.Items.Add($item)
    }
    # The mouse wheel scrolls the page; it does not change the option when passing over it.
    $box.Add_PreviewMouseWheel({
        if (-not $this.IsDropDownOpen) {
            $_.Handled = $true
            $up = New-Object Windows.Input.MouseWheelEventArgs($_.MouseDevice, $_.Timestamp, $_.Delta)
            $up.RoutedEvent = [Windows.UIElement]::MouseWheelEvent
            $this.Parent.RaiseEvent($up)
        }
    })
    $box.Add_SelectionChanged({ Update-Window })
    [void]$stack.Children.Add($box)
    [void](Add-Card $stack)
    $ui[$key] = $box
}
function Add-Field([string]$key, [string]$text, [string]$help, [int]$height = 0) {
    $stack = New-Object Windows.Controls.StackPanel
    [void]$stack.Children.Add((New-Text $text 14.5 'Text' 'SemiBold'))
    [void]$stack.Children.Add((New-Text $help 12.5 'Soft' 'Normal' '0,4,0,10'))
    $box = New-Object Windows.Controls.TextBox
    $box.Style = $res['Input']
    if ($height) { $box.AcceptsReturn = $true; $box.Height = $height; $box.FontFamily = 'Consolas'; $box.VerticalScrollBarVisibility = 'Auto' }
    [Windows.Automation.AutomationProperties]::SetName($box, $text)
    $box.Add_TextChanged({ Update-Window })
    [void]$stack.Children.Add($box)
    [void](Add-Card $stack)
    $ui[$key] = $box
}
function New-Button([string]$text, [string]$tip, [scriptblock]$action) {
    $button = New-Object Windows.Controls.Button
    $button.Content = $text
    $button.Style = $res['Button']
    if ($tip) { $button.ToolTip = $tip }
    $button.Add_Click($action)
    $button
}

# --- Game --------------------------------------------------------------------
Add-Page (L 'Game' 'Juego') (L 'Pick your own copy of the game and prepare it before playing.' 'Elige tu copia del juego y prepárala antes de jugar.')
$stack = New-Object Windows.Controls.StackPanel
[void]$stack.Children.Add((New-Text (L "Your copy's executable" 'Ejecutable de tu copia del juego') 14.5 'Text' 'SemiBold'))
[void]$stack.Children.Add((New-Text (L 'Kept for next time.' 'Se guarda para la próxima vez.') 12.5 'Soft' 'Normal' '0,4,0,10'))
$row = New-Object Windows.Controls.DockPanel
$browse = New-Button (L 'Browse...' 'Elegir...') '' {
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Filter = (L 'Executable' 'Ejecutable') + ' (*.exe)|*.exe'
    if ($ui.Exe.Text -and (Test-Path -LiteralPath $ui.Exe.Text)) { $dialog.InitialDirectory = Split-Path $ui.Exe.Text }
    if ($dialog.ShowDialog($window)) { $ui.Exe.Text = $dialog.FileName }
}
$browse.Margin = '10,0,0,0'
[Windows.Controls.DockPanel]::SetDock($browse, 'Right')
$ui.Exe = New-Object Windows.Controls.TextBox
$ui.Exe.Style = $res['Input']
[Windows.Automation.AutomationProperties]::SetName($ui.Exe, (L "Your copy's executable" 'Ejecutable de tu copia del juego'))
$ui.Exe.Add_TextChanged({ Update-Window })
[void]$row.Children.Add($browse); [void]$row.Children.Add($ui.Exe)
[void]$stack.Children.Add($row)
[void](Add-Card $stack)

$stack = New-Object Windows.Controls.StackPanel
[void]$stack.Children.Add((New-Text (L 'Prepare the shaders' 'Preparar los shaders') 14.5 'Text' 'SemiBold'))
[void]$stack.Children.Add((New-Text (L 'With the game closed, for fewer stutters. Repeat it after a graphics driver update or after changing Safe mode or the renderer patches.' 'Con el juego cerrado, para que haya menos tirones. Hay que repetirlo si actualizas el driver de la gráfica o si cambias Modo seguro o los Parches de render.') 12.5 'Soft' 'Normal' '0,4,0,12'))
$row = New-Object Windows.Controls.WrapPanel
$warm = New-Button (L 'Prepare what was used' 'Preparar lo usado') (L 'What earlier runs used. Quick.' 'Lo que usaste en partidas anteriores. Rápido.') { Start-Emulator 'used' }
$warm.Margin = '0,0,10,0'
$warmAll = New-Button (L 'Prepare everything' 'Preparar todo') (L "Nearly all of the game's shaders, whether you have been there or not." 'Casi todos los shaders del juego, hayas pasado o no por esa zona.') {
    $text = L 'Prepares every shader the emulator has written down (tens of thousands). It can take some ten minutes and a few GB of disk on C:. It can be stopped halfway and continued another day; it stays for later runs.' 'Prepara los shaders que el emulador tiene apuntados (decenas de miles). Puede tardar unos 10 minutos y unos GB de disco en C:. Se puede cerrar a medias y seguir otro día; se queda para las siguientes partidas.'
    if (Show-Dialog (L 'Prepare everything' 'Preparar todo') $text (L 'Start' 'Empezar') (L 'Cancel' 'Cancelar')) { Start-Emulator 'all' }
}
[void]$row.Children.Add($warm); [void]$row.Children.Add($warmAll)
[void]$stack.Children.Add($row)
[void](Add-Card $stack)

# --- Performance -------------------------------------------------------------
Add-Page (L 'Performance' 'Rendimiento') (L 'What changes the speed.' 'Lo que cambia la velocidad.')
Add-Choice 'Build' (L 'Build' 'Build') ([ordered]@{
    'diag' = L 'Diagnostics (target\diag, recommended)' 'Diagnóstico (target\diag, recomendado)'
    'release' = L 'Release (target\release)' 'Release (target\release)'
    'native' = L 'Tuned for your CPU (target-native\diag)' 'Optimizado para tu CPU (target-native\diag)'
}) (L 'Which compiled emulator to start. README.md explains how to build each one.' 'Qué emulador compilado arrancar. README.md explica cómo compilar cada uno.')
Add-Check 'Ports' (L 'Renderer patches (experimental)' 'Parches de render (experimental)') (L "Five patches of the title's renderer that take work off the CPU (VICTORY_PORT_*). Faster, but turn them off to check whether a graphics glitch comes from them." 'Cinco parches del render del juego que quitan trabajo a la CPU (VICTORY_PORT_*). Más rápido, pero desactívalos para comprobar si un fallo gráfico viene de ellos.')
Add-Check 'SectionSplit' (L "Split the game's memory (recommended)" 'Trocear la memoria del juego (recomendado)') (L "Against stutters: maps the game's memory in 16 MB sections (VICTORY_SECTION_MB) so Windows does not stall the emulator when it reorganises RAM." 'Contra los tirones: reparte la memoria del juego en trozos de 16 MB (VICTORY_SECTION_MB), para que Windows no pare al emulador cuando reorganiza la RAM.')
Add-Check 'Safe' (L 'Safe mode' 'Modo seguro') (L 'Turns off the newest optimisations and the renderer patches. Slower. The first thing to try when the game fails a lot.' 'Quita las optimizaciones más nuevas y los parches de render. Va más lento. Es lo primero que hay que probar si el juego falla mucho.')

# --- Picture -----------------------------------------------------------------
Add-Page (L 'Picture' 'Imagen') (L 'Resolution, console profile and effects.' 'Resolución, perfil de consola y efectos.')
Add-Choice 'Console' (L 'Console profile' 'Perfil de consola') ([ordered]@{ 'series-x' = 'Xbox Series X'; 'series-s' = L 'Xbox Series S (1080p, faster)' 'Xbox Series S (1080p, más rápido)' }) (L 'Series X looks better. Series S outputs 1080p, is faster and looks softer.' 'Series X da mejor imagen. Series S sale a 1080p, es más rápido y se ve más blando.')
Add-Choice 'Output' (L 'Resolution' 'Resolución') ([ordered]@{
    '' = L "The game's own (3840 x 2160 on Series X)" 'La del juego (3840 x 2160 en Series X)'
    '2560x1440' = L '2560 x 1440 (renders 1440p and shows it as is)' '2560 x 1440 (dibuja a 1440p y lo muestra tal cual)'
    '1920x1080' = L '1920 x 1080 (renders 720p)' '1920 x 1080 (dibuja a 720p)'; '1664x936' = '1664 x 936'; '1280x720' = '1280 x 720'
}) (L 'Pick the one closest to your monitor: the lower, the less work for the graphics card and the softer the picture. Not used with Series S or FSR 4.' 'Elige la más cercana a tu monitor: cuanto más baja, menos trabajo para la gráfica y menos nitidez. No se usa con Series S ni con FSR 4.')
Add-Check 'RayTracing' 'Ray tracing' (L "The game's ray-traced lighting. Interiors look better, but it is about a third slower." 'La iluminación por ray tracing del juego. Los interiores se ven mejor, pero va alrededor de un tercio más lento.')
Add-Check 'Panel' (L 'Performance panel (F3)' 'Recuadro de rendimiento (F3)') (L 'FPS (native and generated), GPU, VRAM, CPU and RAM in the top left. F3 shows or hides it while playing.' 'FPS (nativos y generados), GPU, VRAM, CPU y RAM arriba a la izquierda. F3 lo muestra u oculta durante la partida.')
Add-Check 'Borderless' (L 'Borderless fullscreen' 'Pantalla completa sin bordes') (L "The game's window covers the whole screen without a frame (VICTORY_BORDERLESS). Needed for the AMD driver's frame generation (AFMF)." 'La ventana del juego ocupa toda la pantalla, sin marco (VICTORY_BORDERLESS). Hace falta para la generación de fotogramas del driver de AMD (AFMF).')
Add-Field 'Adapter' (L 'Graphics card' 'Tarjeta gráfica') (L "Part of its name, e.g. RX 9070, when the PC has more than one (such as the CPU's integrated graphics). Empty: Windows' choice." 'Parte de su nombre, por ejemplo RX 9070, si el PC tiene más de una (como la gráfica integrada de la CPU). Vacío: la que elija Windows.')

# --- Memory ------------------------------------------------------------------
Add-Page (L 'Memory' 'Memoria') (L 'To use less RAM and VRAM.' 'Para gastar menos RAM y VRAM.')
Add-Choice 'Vram' (L 'VRAM for unused textures' 'VRAM para texturas sin usar') ([ordered]@{ '85' = L 'Normal (up to 85 %)' 'Normal (hasta el 85 %)'; '75' = L 'Less (75 %)' 'Menos (75 %)'; '65' = L 'Much less (65 %)' 'Mucho menos (65 %)' }) (L 'How much VRAM may be used before unused textures are let go. The less, the more textures are uploaded again when seen again, which can cost FPS.' 'Cuánta VRAM puede ocuparse antes de soltar texturas sin usar. Cuanto menos, más texturas se vuelven a subir al volver a verlas, y puede costar FPS.')
Add-Check 'LowVram' (L 'Smaller textures' 'Texturas más pequeñas') (L 'Textures up to 512 a side instead of 1024. Less VRAM, a softer picture.' 'Texturas de hasta 512 por lado en vez de 1024. Menos VRAM, imagen más blanda.')
Add-Check 'Evict' (L 'Let go of unused textures (RAM leak fix)' 'Soltar texturas sin usar (arreglo de fuga de RAM)') (L 'VICTORY_PLACED_EVICT. Turn it off only if odd textures or new crashes appear.' 'VICTORY_PLACED_EVICT. Desactívalo solo si salen texturas raras o cuelgues nuevos.')
Add-Check 'Filler' (L 'Clean texture views (RAM leak fix)' 'Limpiar las vistas de texturas (arreglo de fuga de RAM)') (L 'VICTORY_PLACED_FILLER. Same as above.' 'VICTORY_PLACED_FILLER. Igual que el anterior.')
Add-Check 'ListTrim' (L 'Let go of unused draw lists' 'Soltar listas de dibujo sin usar') (L "Frees the RAM of lists that have not been needed for a minute (VICTORY_LIST_TRIM)." 'Libera la RAM de listas que llevan un minuto sin hacer falta (VICTORY_LIST_TRIM).')

# --- Experimental ------------------------------------------------------------
Add-Page 'Experimental' (L 'Not proven yet. Change one thing at a time, so you know what made the difference.' 'Aún sin demostrar. Cambia una cosa cada vez, para saber qué ha sido.')
Add-Section (L 'Upscaling and frame generation' 'Escalado y generación de fotogramas')
Add-Choice 'Fsr' (L 'FSR 4 to 4K' 'FSR 4 a 4K') ([ordered]@{ '' = L 'Off' 'Desactivado'; 'quality' = L 'Quality (renders 2560 x 1440)' 'Calidad (dibuja a 2560 x 1440)'; 'balanced' = L 'Balanced (2258 x 1270)' 'Equilibrado (2258 x 1270)'; 'performance' = L 'Performance (1920 x 1080)' 'Rendimiento (1920 x 1080)' }) (L "AMD's upscaler with a 4K output. Needs AMD's signed FidelityFX DLLs (fidelityfx_dir in victory.toml, see README.md). Series X only." 'Escalador de AMD con salida a 4K. Necesita las DLL FidelityFX firmadas por AMD (fidelityfx_dir en victory.toml, ver README.md). Solo con Series X.')
Add-Check 'FrameGen' (L 'Frame generation' 'Generación de fotogramas') (L "The graphics card makes a frame between every two of the game's, from its motion vectors (VICTORY_FSR_FRAMEGEN). FSR 4 to 4K only." 'La gráfica crea un fotograma entre cada dos del juego con sus vectores de movimiento (VICTORY_FSR_FRAMEGEN). Solo con FSR 4 a 4K.')
Add-Choice 'FrameGenVersion' (L 'Frame generation version' 'Versión de la generación de fotogramas') ([ordered]@{ '3' = 'FSR 3.1'; '4' = 'FSR 4' }) (L 'FSR 4 needs a DLL that has it (VICTORY_FRAMEGEN_VERSION).' 'FSR 4 necesita una DLL que la tenga (VICTORY_FRAMEGEN_VERSION).')
Add-Check 'Hudless' (L 'Interpolate without the HUD' 'Interpolar sin el HUD') (L 'Gives frame generation the picture without the HUD, against a flickering HUD (on unless VICTORY_FRAMEGEN_HUDLESS=0). Known issue: the HUD can still flicker.' 'Da a la generación de fotogramas la imagen sin el HUD, contra el parpadeo del HUD (activo salvo VICTORY_FRAMEGEN_HUDLESS=0). Problema conocido: el HUD aún puede parpadear.')
Add-Section (L 'Performance' 'Rendimiento')
Add-Check 'CardSmall' (L 'More buffers on the graphics card' 'Más búferes en la gráfica') (L 'Moves the comparing of 1 to 4 MB buffers from the CPU to the graphics card (VICTORY_CARD_BUFFERS_MIN_MB=1). A little more VRAM.' 'Pasa a la gráfica la comparación de búferes de 1 a 4 MB que hace la CPU (VICTORY_CARD_BUFFERS_MIN_MB=1). Algo más de VRAM.')
Add-Check 'WideSpin' (L 'Helper threads stay awake between jobs' 'Hilos despiertos entre trabajos') (L 'Helper threads wait 0.2 ms awake before sleeping (VICTORY_WIDE_SPIN=200). More CPU use.' 'Los hilos de ayuda esperan 0,2 ms despiertos antes de dormirse (VICTORY_WIDE_SPIN=200). Gasta más CPU.')
Add-Check 'PipelineWait' (L 'Wait less for new shaders' 'Esperar menos a los shaders nuevos') (L 'At most 50 ms a frame instead of 500 (VICTORY_PIPELINE_WAIT_MS). Fewer stutters, but an object may appear late.' 'Como mucho 50 ms por frame en vez de 500 (VICTORY_PIPELINE_WAIT_MS). Menos tirones, pero un objeto puede tardar en aparecer.')
Add-Section (L 'Picture' 'Imagen')
Add-Check 'Ring' (L "Bigger game ring buffer" 'Búfer circular del juego más grande') (L "The game's per-frame data buffer goes from 8 to 16 MB, aligned to 256 bytes (VICTORY_TITLE_RING_PAGES=64, VICTORY_TITLE_CBV_ALIGN=256). Against objects popping in and out." 'El búfer de datos por frame del juego pasa de 8 a 16 MB, alineado a 256 bytes (VICTORY_TITLE_RING_PAGES=64, VICTORY_TITLE_CBV_ALIGN=256). Contra objetos que aparecen y desaparecen.')
Add-Check 'PickedWrites' (L 'Follow writes that were lost' 'Seguir escrituras que se perdían') (L 'Returns to the game data some shaders write that now stay on the graphics card (VICTORY_PICKED_WRITES=2). Can cost FPS.' 'Devuelve al juego datos que algunos shaders escriben y que se quedan en la gráfica (VICTORY_PICKED_WRITES=2). Puede costar FPS.')
Add-Section (L 'Memory' 'Memoria')
Add-Check 'PreludePool' (L 'Shared helper lists' 'Listas auxiliares compartidas') (L 'Between 0.5 and 2 GB less RAM (VICTORY_PRELUDE_POOL).' 'Entre 0,5 y 2 GB menos de RAM (VICTORY_PRELUDE_POOL).')

# --- Advanced ----------------------------------------------------------------
Add-Page (L 'Advanced' 'Avanzado') (L 'Leave as it is unless you are hunting a bug.' 'Déjalo como está salvo para buscar un fallo.')
Add-Check 'NoReuse' (L 'Recover shaders that failed' 'Recuperar shaders que fallaban') (L "Translates differently the shaders listed in the cache's no-reuse.txt, which made AMD's compiler fail (VICTORY_NO_REUSE)." 'Traduce de otra forma los shaders de no-reuse.txt de la caché, que hacían fallar al compilador de AMD (VICTORY_NO_REUSE).')
Add-Field 'Extra' (L 'Other settings' 'Otros ajustes') (L 'One per line, like VICTORY_AMBIENT=0.6. They win over everything above.' 'Uno por línea, como VICTORY_AMBIENT=0.6. Mandan sobre todo lo anterior.') 92

# --- Bar on the left ---------------------------------------------------------
function Add-Link([string]$text, [string]$tip, [scriptblock]$action) {
    $button = New-Button $text $tip $action
    $button.Margin = '0,6,0,0'
    $button.Padding = '12,7'
    $button.FontSize = 13
    [void]$links.Children.Add($button)
}
Add-Link (L 'Saves' 'Partidas') (L 'Opens the folder of what games save.' 'Abre la carpeta de lo que guardan los juegos.') { Open-Folder (Join-Path $dataDir 'data') }
Add-Link (L 'Logs' 'Registros') (L 'Opens the folder of the run logs.' 'Abre la carpeta de los registros.') { Open-Folder $dataDir }
Add-Link (L 'Guide' 'Guía') (L 'Opens README.md.' 'Abre README.md.') { Start-Process notepad.exe -ArgumentList "`"$(Join-Path $root 'README.md')`"" }
Add-Link (L 'Recommended values' 'Valores recomendados') (L 'Back to the recommended options. The executable stays.' 'Vuelve a las opciones recomendadas. El ejecutable se queda.') {
    $o = [ordered]@{}
    foreach ($k in $defaults.Keys) { $o[$k] = $defaults[$k] }
    $o.Exe = $ui.Exe.Text
    Set-Options $o
}

function Get-Options {
    $o = [ordered]@{}
    foreach ($k in $defaults.Keys) {
        $c = $ui[$k]
        $o[$k] = if ($c -is [Windows.Controls.CheckBox]) { [bool]$c.IsChecked }
        elseif ($c -is [Windows.Controls.ComboBox]) { [string]$c.Items[[Math]::Max(0, $c.SelectedIndex)].Tag }
        else { $c.Text.Trim() }
    }
    $o
}
function Set-Options($o) {
    $script:loading = $true
    foreach ($k in $defaults.Keys) {
        $c = $ui[$k]
        if ($c -is [Windows.Controls.CheckBox]) { $c.IsChecked = $o[$k] }
        elseif ($c -is [Windows.Controls.ComboBox]) {
            $at = 0
            for ($i = 0; $i -lt $c.Items.Count; $i++) { if ($c.Items[$i].Tag -eq $o[$k]) { $at = $i } }
            $c.SelectedIndex = $at
        } else { $c.Text = $o[$k] }
    }
    $script:loading = $false
    Update-Window
}
$fsrReady = Test-Fsr
function Update-Window {
    if ($script:loading) { return }
    $o = Get-Options
    $seriesS = $o.Console -eq 'series-s'
    if ($o.Fsr -and -not $fsrReady) { $ui.Fsr.SelectedIndex = 0; return }
    $ui.Ports.IsEnabled = -not $o.Safe
    $ui.Fsr.IsEnabled = $fsrReady -and -not $seriesS
    $ui.Output.IsEnabled = -not $seriesS -and -not ($o.Fsr -and $fsrReady)
    $ui.FrameGen.IsEnabled = [bool]$o.Fsr -and -not $seriesS
    $ui.FrameGenVersion.IsEnabled = $ui.FrameGen.IsEnabled -and $o.FrameGen
    $ui.Hudless.IsEnabled = $ui.FrameGenVersion.IsEnabled
    try {
        $preview.Text = Get-PlayCommand $o ''
        $problem = if (-not $o.Exe) { L 'Pick the game executable on the Game page.' 'Elige el ejecutable del juego en la página Juego.' }
        elseif (-not (Test-Path -LiteralPath $o.Exe -PathType Leaf)) { L 'That executable is not there.' 'No encuentro ese ejecutable.' }
        else { '' }
        $warm.IsEnabled = $true; $warmAll.IsEnabled = $true
    } catch {
        $problem = ($_.Exception.Message -split "`n")[0]
        $preview.Text = ''
        $warm.IsEnabled = $false; $warmAll.IsEnabled = $false
    }
    $start.IsEnabled = -not $problem
    $status.Foreground = if ($problem) { $res['Bad'] } else { $res['Soft'] }
    $status.Text = if ($problem) { $problem } else {
        $(if ($seriesS) { 'Series S' } else { 'Series X, ' + $(if ($o.Fsr) { L 'FSR 4 to 4K' 'FSR 4 a 4K' } elseif ($o.Output) { $o.Output.Replace('x', ' x ') } else { L "game's resolution" 'resolución del juego' }) }) +
        $(if ($o.Safe) { L ' · safe mode' ' · modo seguro' }) + $(if ($o.RayTracing) { ' · ray tracing' }) + (L ' · ready to play' ' · listo para jugar')
    }
}
# A notice in the window's colours. Returns whether $yes was pressed.
function Show-Dialog([string]$heading, [string]$text, [string]$yes = '', [string]$no = '') {
    if (-not $yes) { $yes = L 'OK' 'Entendido' }
    $box = New-Object Windows.Window
    $box.Title = $heading; $box.Owner = $window; $box.WindowStartupLocation = 'CenterOwner'; $box.ResizeMode = 'NoResize'
    $box.SizeToContent = 'Height'; $box.Width = 480; $box.ShowInTaskbar = $false
    $box.Background = $res['Back']; $box.FontFamily = 'Segoe UI'; $box.FontSize = 14
    $box.Resources.MergedDictionaries.Add($res)
    $box.Add_SourceInitialized({ Set-DarkTitle $this })
    $stack = New-Object Windows.Controls.StackPanel
    $stack.Margin = '24'
    [void]$stack.Children.Add((New-Text $heading 18 'Text' 'SemiBold'))
    [void]$stack.Children.Add((New-Text $text 13.5 'Soft' 'Normal' '0,10,0,20'))
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'
    if ($no) {
        $cancel = New-Button $no '' { [Windows.Window]::GetWindow($this).DialogResult = $false }
        $cancel.IsCancel = $true; $cancel.Margin = '0,0,10,0'
        [void]$row.Children.Add($cancel)
    }
    $accept = New-Button $yes '' { [Windows.Window]::GetWindow($this).DialogResult = $true }
    $accept.IsDefault = $true
    $accept.Background = $res['Accent']; $accept.Foreground = $res['OnAccent']
    if (-not $no) { $accept.IsCancel = $true }
    [void]$row.Children.Add($accept)
    [void]$stack.Children.Add($row)
    $box.Content = $stack
    [bool]$box.ShowDialog()
}
function Set-DarkTitle($w) {
    $on = 1
    [void][Amethyst.Dwm]::DwmSetWindowAttribute((New-Object Windows.Interop.WindowInteropHelper($w)).Handle, 20, [ref]$on, 4)
}
function Start-Emulator([string]$warmUp) {
    if (Get-Process victory -ErrorAction SilentlyContinue) {
        [void](Show-Dialog (L 'The emulator is already running' 'El emulador ya está abierto') (L 'Close it before starting again.' 'Ciérralo antes de empezar otra vez.'))
        return
    }
    Sync-Config
    $o = Get-Options
    $exe = Get-EmulatorPath $o.Build
    if (-not (Test-Path -LiteralPath $exe)) {
        [void](Show-Dialog (L 'The emulator is not built' 'Falta el emulador') ((L 'Build it first (README.md):' 'Hay que compilarlo antes (README.md):') + "`n`n$exe"))
        return
    }
    Save-Config $o
    $command = (Get-PlayCommand $o $warmUp) + "; Read-Host '" + (L 'Done. Press Enter to close' 'Terminado. Pulsa Intro para cerrar') + "'"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    Start-Process powershell.exe -WorkingDirectory $root -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
}
function Open-Folder([string]$path) {
    if (Test-Path -LiteralPath $path) { Start-Process explorer.exe -ArgumentList "`"$path`"" } else { [void](Show-Dialog (L 'Not there yet' 'Todavía no existe') $path) }
}

$start.Add_Click({ Start-Emulator '' })
$tabs.Add_SelectionChanged({
    for ($i = 0; $i -lt $pages.Children.Count; $i++) {
        $pages.Children[$i].Visibility = if ($i -eq $tabs.SelectedIndex) { 'Visible' } else { 'Collapsed' }
    }
})
$window.Add_SourceInitialized({ Set-DarkTitle $window })
$window.Add_Closing({ Sync-Config; Save-Config (Get-Options) })
# Coming back to the window, another program may have changed the settings.
$window.Add_Activated({ Sync-Config })
$script:known = $null
Sync-Config
$tabs.SelectedIndex = 0
[void]$window.ShowDialog()
