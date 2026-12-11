[Setup]
AppName=FFmpeg Studio
AppVersion=1.0.0
AppPublisher=FFmpeg Studio
DefaultDirName={autopf}\FFmpeg Studio
DefaultGroupName=FFmpeg Studio
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\ffmpeg_studio.exe
OutputDir=..\installer_output
OutputBaseFilename=FFmpegStudio-Setup
Compression=lzma2/fast
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\FFmpeg Studio"; Filename: "{app}\ffmpeg_studio.exe"; IconFilename: "{app}\ffmpeg_studio.exe"
Name: "{autodesktop}\FFmpeg Studio"; Filename: "{app}\ffmpeg_studio.exe"; IconFilename: "{app}\ffmpeg_studio.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\ffmpeg_studio.exe"; Description: "Launch FFmpeg Studio"; Flags: nowait postinstall skipifsilent
