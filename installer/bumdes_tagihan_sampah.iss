[Setup]
AppId={{BUMDES-PW-IURAN-SAMPAH-2026}
AppName=Penagihan Iuran Sampah BUMDes Pundung Wangi
AppVersion=2.3.0
AppPublisher=BUMDes Pundung Wangi
DefaultDirName={autopf}\BUMDes Pundung Wangi\Tagihan Sampah
DefaultGroupName=BUMDes Pundung Wangi
OutputDir=Output
OutputBaseFilename=Setup-Tagihan-Sampah-BUMDes-v2.3.0
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\iuran_sampah_bumdes.exe
Compression=lzma
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "indonesian"; MessagesFile: "compiler:Languages\Indonesian.isl"

[Tasks]
Name: "desktopicon"; Description: "Buat shortcut di Desktop"; GroupDescription: "Shortcut tambahan:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Tagihan Sampah BUMDes"; Filename: "{app}\iuran_sampah_bumdes.exe"
Name: "{group}\Uninstall Tagihan Sampah"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Tagihan Sampah BUMDes"; Filename: "{app}\iuran_sampah_bumdes.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\iuran_sampah_bumdes.exe"; Description: "Jalankan aplikasi sekarang"; Flags: nowait postinstall skipifsilent
