#ifndef AppVersion
  #define AppVersion "0.2.0"
#endif

#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\dist"
#endif

[Setup]
AppId={{8E9B2D3E-4C1A-4D7A-9E6F-3A5B8C1D2E4F}
AppName=MyNet
AppVersion={#AppVersion}
AppPublisher=MyNet
DefaultDirName={localappdata}\Programs\MyNet
DefaultGroupName=MyNet
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=MyNetSetup-{#AppVersion}-windows-x64
SetupIconFile=..\assets\tray_icon.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Default.isl,ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "userdata\*"

[Icons]
Name: "{autoprograms}\MyNet"; Filename: "{app}\mynet.exe"
Name: "{autodesktop}\MyNet"; Filename: "{app}\mynet.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\mynet.exe"; Description: "{cm:LaunchProgram,MyNet}"; Flags: nowait postinstall skipifsilent
