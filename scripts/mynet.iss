#ifndef AppVersion
  #define AppVersion "0.3.2"
#endif

#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\dist"
#endif

[Setup]
AppId={{8E9B2D3E-4C1A-4D7A-9E6F-3A5B8C1D2E4F}
AppName=云梭
AppVersion={#AppVersion}
AppPublisher=云梭
DefaultDirName={localappdata}\Programs\云梭
DefaultGroupName=云梭
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=云梭安装程序-{#AppVersion}-windows-x64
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

[InstallDelete]
Type: files; Name: "{app}\mynet.exe"
Type: files; Name: "{app}\mynet-helper.exe"

[Icons]
Name: "{autoprograms}\云梭"; Filename: "{app}\云梭.exe"
Name: "{autodesktop}\云梭"; Filename: "{app}\云梭.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\云梭.exe"; Description: "{cm:LaunchProgram,云梭}"; Flags: nowait postinstall skipifsilent
