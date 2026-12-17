#ifndef MyAppVersion
  #define MyAppVersion "1.0.1.3"
#endif

[Setup]
AppId={{A0E0322D-56F8-4BA9-A87C-AD7808AB78C1}
AppName=Academy Portal
AppVersion={#MyAppVersion}
DefaultDirName=D:\Academy_Portal_Windows
UsePreviousAppDir=no
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=..
OutputBaseFilename=Academy_Portal_Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
Uninstallable=yes
SetupIconFile=..\windows\runner\resources\app_icon.ico

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autodesktop}\Academy Portal"; Filename: "{app}\academy_portal.exe"
Name: "{userprograms}\Academy Portal"; Filename: "{app}\academy_portal.exe"

[Run]
Filename: "{app}\academy_portal.exe"; Flags: nowait
