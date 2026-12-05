; Instalador do Windows (Inno Setup 6). Gerado por gerar_instalador.ps1, que passa /DVersao=<versão do pubspec.yaml>.
#ifndef Versao
  #define Versao "0.0.0"
#endif

[Setup]
AppId={{BB944200-4B3C-4D33-8A85-E5B181746558}
AppName=Vida e Ministério
AppVersion={#Versao}
AppVerName=Vida e Ministério {#Versao}
AppPublisher=Vida e Ministério
DefaultDirName={autopf}\Vida e Ministerio
DefaultGroupName=Vida e Ministério
UninstallDisplayIcon={app}\vida_ministerio.exe
OutputDir=..\..\dist
OutputBaseFilename=vida-ministerio-{#Versao}-windows-instalador
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern

[Languages]
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Vida e Ministério"; Filename: "{app}\vida_ministerio.exe"
Name: "{autodesktop}\Vida e Ministério"; Filename: "{app}\vida_ministerio.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\vida_ministerio.exe"; Description: "{cm:LaunchProgram,Vida e Ministério}"; Flags: nowait postinstall skipifsilent
