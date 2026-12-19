#define AppName GetEnv("VOIDCORE_BUILD_NAME")
#define AppVersion GetEnv("VOIDCORE_VERSION")
#define AppArch GetEnv("VOIDCORE_ARCH")
#define PublishDir GetEnv("VOIDCORE_PUBLISH_DIR")
#define AppPublisher "VOIDCORE"
#define AppExeName "VOIDCORE.exe"

[Setup]
AppId={{B1A1A62D-9F3C-4D56-AE15-9D8F4A4E0001}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\VOIDCORE
DefaultGroupName=VOIDCORE
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename={#AppName}-{#AppVersion}-Windows-{#AppArch}-Setup
#if AppArch == "x64"
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
#else
ArchitecturesAllowed=x86
#endif
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\{#AppExeName}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\VOIDCORE"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\VOIDCORE"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Launch VOIDCORE"; Flags: postinstall nowait skipifsilent
