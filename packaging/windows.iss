[Setup]
AppId=io.github.rlaope.DesktopParty
AppName=DeltaPet
AppVersion=1.3.2
AppPublisher=rlaope
DefaultDirName={localappdata}\Programs\DeltaPet
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
DisableProgramGroupPage=yes
DisableDirPage=yes
UsePreviousAppDir=yes
CloseApplications=yes
CloseApplicationsFilter=DeltaPet.exe,DesktopParty.exe
SetupIconFile=..\Windows\Party.ico
UninstallDisplayIcon={app}\DeltaPet.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=..\build
OutputBaseFilename=DeltaPet-Windows

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\win\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "*.pdb"

; Preserve the original AppId and previous install directory for in-place upgrades.
; Only remove legacy application binaries and shortcuts, never the preferences directory.
[InstallDelete]
Type: files; Name: "{app}\DesktopParty.exe"
Type: files; Name: "{app}\DesktopParty.dll"
Type: files; Name: "{app}\DesktopParty.deps.json"
Type: files; Name: "{app}\DesktopParty.runtimeconfig.json"
Type: files; Name: "{app}\DesktopParty.pdb"
Type: files; Name: "{autoprograms}\Desktop Party.lnk"
Type: files; Name: "{autodesktop}\Desktop Party.lnk"

[Icons]
Name: "{autoprograms}\DeltaPet"; Filename: "{app}\DeltaPet.exe"
Name: "{autodesktop}\DeltaPet"; Filename: "{app}\DeltaPet.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\DeltaPet.exe"; Description: "{cm:LaunchProgram,DeltaPet}"; Flags: nowait postinstall skipifsilent
