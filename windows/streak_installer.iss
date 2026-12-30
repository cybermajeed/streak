[Setup]
AppId={{8E9B7C54-3F1D-4A2E-9D42-6F1C8B2A9E01}
AppName=Streak
AppVersion=3.2.2
AppPublisher=cybermajeed
AppPublisherURL=https://github.com/cybermajeed/streak
DefaultDirName={localappdata}\Programs\Streak
DefaultGroupName=Streak
AllowNoIcons=yes
PrivilegesRequired=lowest
OutputDir=..\release\windows
OutputBaseFilename=Streak-Setup
SetupIconFile=runner\resources\app_icon.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Streak"; Filename: "{app}\Streak.exe"
Name: "{autodesktop}\Streak"; Filename: "{app}\Streak.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Streak.exe"; Description: "{cm:LaunchProgram,Streak}"; Flags: nowait postinstall skipifsilent
