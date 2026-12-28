[Setup]
AppId=GifRelay
AppName=GifRelay
AppVersion=1.2.2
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
Compression=lzma2/max
SolidCompression=yes

; Versions through 1.2.1 installed the .NET runtime beside the app.
[InstallDelete]
Type: files; Name: "{app}\*.dll"
Type: files; Name: "{app}\*.json"
Type: filesandordirs; Name: "{app}\??"
Type: filesandordirs; Name: "{app}\??-*"

[Files]
Source: "..\Builds\windows\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion; Excludes: "*.pdb"

[Icons]
Name: "{userprograms}\GifRelay"; Filename: "{app}\GifRelay.exe"

[Run]
Filename: "{app}\GifRelay.exe"; Flags: nowait skipifsilent
