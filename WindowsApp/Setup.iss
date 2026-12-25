[Setup]
AppId=GifRelay
AppName=GifRelay
AppVersion=1.2.1
DefaultDirName={localappdata}\Programs\GifRelay
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
MinVersion=10.0.19041
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableWelcomePage=yes
DisableFinishedPage=yes
SetupIconFile=GifRelay.ico
UninstallDisplayIcon={app}\GifRelay.exe
OutputDir=..\Builds
OutputBaseFilename=GifRelay-Setup-x64
Compression=lzma2/fast
SolidCompression=yes

[Files]
Source: "..\Builds\windows\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion; Excludes: "*.pdb"

[Icons]
Name: "{userprograms}\GifRelay"; Filename: "{app}\GifRelay.exe"

[Run]
Filename: "{app}\GifRelay.exe"; Flags: nowait skipifsilent
