; =============================================================================
; On-Par & Toros Kurumsal Otomotiv ERP — Inno Setup 6 Windows Kurulum Betiği
; =============================================================================
; Kullanım:
;   1. Release derlemesi alın:
;        flutter build windows --release
;   2. Inno Setup Compiler (ISCC.exe) ile bu dosyayı derleyin:
;        iscc installer\onpar_erp_setup.iss
;   3. Çıktı: installer\output\OnPar_Toros_ERP_Setup_v4.8.0.exe
; =============================================================================

#define MyAppName "On-Par & Toros Otomotiv ERP"
#define MyAppShortName "On-Par ERP"
#define MyAppVersion "4.8.0"
#define MyAppPublisher "On-Par & Toros Otomotiv"
#define MyAppExeName "on_par.exe"
#define ReleaseBuildDir "..\build\windows\x64\runner\Release"

[Setup]
; Uygulamaya özel sabit GUID (güncellemelerin mevcut kurulumu tanıması için değiştirmeyin)
AppId={{8D4F6E2A-7B19-4C31-A95E-0F2C814B9E47}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\OnPar_Toros_ERP
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=output
OutputBaseFilename=OnPar_Toros_ERP_Setup_v{#MyAppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
RestartApplications=no
MinVersion=10.0.17763

[Languages]
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: checkedonce

[InstallDelete]
; Eski sürümlerin düz metin olarak bıraktığı .env dosyasını güncellemede sil
Type: files; Name: "{app}\data\flutter_assets\.env"

[Files]
; Ana uygulama ve tüm Flutter Windows release DLL / data dosyaları
Source: "{#ReleaseBuildDir}\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseBuildDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseBuildDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppShortName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppShortName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppShortName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
