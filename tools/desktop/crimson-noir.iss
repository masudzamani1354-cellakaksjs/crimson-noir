; Windows installer for Crimson Noir (Inno Setup 6). Built by .github/workflows/build-desktop.yml:
;   iscc /DAppVersion=1.0.<run> /DSourceDir=<flutter Release dir> /DOutDir=<dist> [/DArchAllowed=arm64 /DOutBase=...] tools\desktop\crimson-noir.iss
; Per-user install (no admin rights needed), Start-menu + optional desktop shortcut, uninstaller.
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\app\build\windows\x64\runner\Release"
#endif
#ifndef OutDir
  #define OutDir "..\..\dist"
#endif
; x64compatible (x64 build; also installs on Windows 11 on Arm, where x64 apps run emulated) or arm64 (arm64 build)
#ifndef ArchAllowed
  #define ArchAllowed "x64compatible"
#endif
#ifndef OutBase
  #define OutBase "crimson-noir-windows-x64-setup"
#endif

[Setup]
AppId={{5C7E24A2-D4C4-46F2-862D-037D12EA90D4}
AppName=Crimson Noir
AppVersion={#AppVersion}
AppPublisher=Crimson Noir
DefaultDirName={localappdata}\Programs\Crimson Noir
DefaultGroupName=Crimson Noir
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed={#ArchAllowed}
ArchitecturesInstallIn64BitMode={#ArchAllowed}
OutputDir={#OutDir}
OutputBaseFilename={#OutBase}
SetupIconFile=..\..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\crimson_noir.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Crimson Noir"; Filename: "{app}\crimson_noir.exe"
Name: "{autodesktop}\Crimson Noir"; Filename: "{app}\crimson_noir.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\crimson_noir.exe"; Description: "{cm:LaunchProgram,Crimson Noir}"; Flags: nowait postinstall skipifsilent
