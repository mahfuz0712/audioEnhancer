; ---------------------------------------------------------------------------
; Audio Enhancer - Inno Setup script
;
; How to build:
;   1. Run `make` first, so dist\AudioEnhancer.exe, dist\WebView2Loader.dll and dist\ui exist.
;   2. Keep the folder VBCABLE_Driver_Pack45 next to this file (it is bundled into the installer).
;   3. Open this file in "Inno Setup Compiler" (version 6.3 or newer) and press Ctrl+F9.
;   4. The installer is written to release\AudioEnhancer-Setup.exe
;
; What the installer does:
;   - installs the app + shortcuts + uninstaller
;   - contains the VB-Cable driver pack (no internet needed). The wizard has a page
;     "Virtual audio driver" with an [Install Driver] button. Clicking it unpacks the pack
;     to a temp folder and starts the setup that matches the PC:
;         32-bit Windows  -> VBCABLE_Setup.exe
;         64-bit Windows  -> VBCABLE_Setup_x64.exe   (x64 and ARM64)
;     and a restart is asked for at the end.
;   (Windows itself always shows a "Install this device software?" prompt for the driver.)
; ---------------------------------------------------------------------------

#define MyAppName    "Audio Enhancer"
#define MyAppExe     "AudioEnhancer.exe"
; The version is read from the built exe (set in src\version.h), so it is always in sync with the app.
; Use the SAME number as the tag of the GitHub release you upload this installer to (e.g. 1.0.1).
#define MyAppVersion GetStringFileInfo("dist\AudioEnhancer.exe", PRODUCT_VERSION)

[Setup]
AppId={{4F75FC7C-4BB4-4FD5-88D8-7610A0DF2641}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppName}
DefaultDirName={autopf}\{#MyAppName}
DisableProgramGroupPage=yes
OutputDir=release
OutputBaseFilename=AudioEnhancer-Setup
SetupIconFile=assets\app.ico
UninstallDisplayIcon={app}\{#MyAppExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Ask a running copy to close before updating. The app lives in the system tray, and it
; exits cleanly when the installer asks it to (it also restores your normal output device).
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"
; Ticked by default. It writes the same "Run" entry that Settings > "Start with Windows" in the app uses,
; so the toggle in the app shows the right state and can switch it off later.
Name: "startup"; Description: "Start Audio Enhancer when Windows starts (hidden in the system tray)"; GroupDescription: "Startup:"

[Files]
Source: "dist\{#MyAppExe}";        DestDir: "{app}"; Flags: ignoreversion
Source: "dist\WebView2Loader.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "dist\ui\*";               DestDir: "{app}\ui"; Flags: ignoreversion recursesubdirs createallsubdirs
; The VB-Cable driver pack is stored inside the installer but NOT copied to the app folder
; (dontcopy). It is only unpacked to a temp folder when [Install Driver] is clicked.
Source: "VBCABLE_Driver_Pack45\*"; DestDir: "{tmp}"; Flags: dontcopy

[Registry]
; Start with Windows (current user). --tray = start hidden in the tray, no window pops up at sign-in.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "AudioEnhancer"; ValueData: """{app}\{#MyAppExe}"" --tray"; Tasks: startup; Flags: uninsdeletevalue
; Always remove the entry on uninstall, even if it was switched on later from the app's Settings page.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "AudioEnhancer"; Flags: uninsdeletevalue

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"
Name: "{autodesktop}\{#MyAppName}";  Filename: "{app}\{#MyAppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExe}"; Description: "Launch {#MyAppName}"; Flags: nowait postinstall skipifsilent; Check: CanLaunchNow

[Code]
// NOTE: no line in this section may START with the # character. The Inno Setup
// preprocessor treats such lines as directives. Keep #13#10 in the middle or at the end of a line.

var
  NeedsReboot: Boolean;
  DriverPage: TWizardPage;
  DriverStatusLabel: TNewStaticText;
  DriverButton: TNewButton;

// True when a VB-Cable driver file is present in System32\drivers (any Windows version / architecture)
function CableInstalled: Boolean;
var
  FindRec: TFindRec;
begin
  Result := False;
  if FindFirst(ExpandConstant('{sys}\drivers\vbaudio_cable*.sys'), FindRec) then
  begin
    Result := True;
    FindClose(FindRec);
  end;
end;

// Picks the driver setup that matches the Windows architecture
function DriverSetupName: String;
begin
  if ProcessorArchitecture = paX86 then
    Result := 'VBCABLE_Setup.exe'
  else
    Result := 'VBCABLE_Setup_x64.exe';
end;

function ArchitectureText: String;
begin
  if ProcessorArchitecture = paX86 then
    Result := '32-bit (x86)'
  else
    Result := '64-bit';
end;

function CanLaunchNow: Boolean;
begin
  // The virtual device only works after a restart, so don't offer to launch before that
  Result := not NeedsReboot;
end;

function NeedRestart(): Boolean;
begin
  Result := NeedsReboot;
end;

procedure UpdateDriverStatus;
begin
  if NeedsReboot then
    DriverStatusLabel.Caption := 'Status: the driver was installed. A restart is needed to finish (you will be asked at the end of setup).'
  else if CableInstalled then
    DriverStatusLabel.Caption := 'Status: the VB-Cable driver is already installed.'
  else
    DriverStatusLabel.Caption := 'Status: the VB-Cable driver is NOT installed yet.';
end;

procedure InstallDriverClick(Sender: TObject);
var
  SetupExe: String;
  ResultCode: Integer;
begin
  if CableInstalled and (not NeedsReboot) then
    if MsgBox('The VB-Cable driver seems to be installed already.' + #13#10 +
              'Run the driver setup again anyway?', mbConfirmation, MB_YESNO) = IDNO then
      Exit;

  // 1) unpack the bundled driver pack to the temp folder
  try
    ExtractTemporaryFiles('*');
  except
    MsgBox('The driver files could not be unpacked:' + #13#10 + GetExceptionMessage, mbError, MB_OK);
    Exit;
  end;

  SetupExe := ExpandConstant('{tmp}\') + DriverSetupName;
  if not FileExists(SetupExe) then
  begin
    MsgBox('The driver setup (' + DriverSetupName + ') was not found inside the installer.', mbError, MB_OK);
    Exit;
  end;

  // 2) run the setup that matches this PC. Windows still shows its own driver confirmation prompt.
  DriverButton.Enabled := False;
  WizardForm.NextButton.Enabled := False;
  WizardForm.BackButton.Enabled := False;
  DriverStatusLabel.Caption := 'Installing the driver... click "Install" in the Windows prompt.';
  try
    if Exec(SetupExe, '-i -h', ExpandConstant('{tmp}'), SW_SHOW, ewWaitUntilTerminated, ResultCode) then
      NeedsReboot := True
    else
      MsgBox('The driver setup could not be started:' + #13#10 + SysErrorMessage(ResultCode), mbError, MB_OK);
  finally
    DriverButton.Enabled := True;
    WizardForm.NextButton.Enabled := True;
    WizardForm.BackButton.Enabled := True;
    UpdateDriverStatus;
  end;
end;

procedure InitializeWizard;
var
  Info: TNewStaticText;
begin
  DriverPage := CreateCustomPage(wpSelectTasks, 'Virtual audio driver',
    'Audio Enhancer needs the VB-Cable virtual audio device.');

  Info := TNewStaticText.Create(DriverPage);
  Info.Parent := DriverPage.Surface;
  Info.AutoSize := False;
  Info.WordWrap := True;
  Info.Left := 0;
  Info.Top := 0;
  Info.Width := DriverPage.SurfaceWidth;
  Info.Height := ScaleY(70);
  Info.Caption := 'The driver is included in this installer, no internet is needed. ' +
    'Click "Install Driver" to start it (you only need to do this once).' + #13#10 + #13#10 +
    'Detected system: Windows ' + ArchitectureText + '. The matching driver setup (' + DriverSetupName + ') will be used.';

  DriverStatusLabel := TNewStaticText.Create(DriverPage);
  DriverStatusLabel.Parent := DriverPage.Surface;
  DriverStatusLabel.AutoSize := False;
  DriverStatusLabel.WordWrap := True;
  DriverStatusLabel.Left := 0;
  DriverStatusLabel.Top := Info.Top + Info.Height + ScaleY(8);
  DriverStatusLabel.Width := DriverPage.SurfaceWidth;
  DriverStatusLabel.Height := ScaleY(34);
  DriverStatusLabel.Font.Style := [fsBold];

  DriverButton := TNewButton.Create(DriverPage);
  DriverButton.Parent := DriverPage.Surface;
  DriverButton.Left := 0;
  DriverButton.Top := DriverStatusLabel.Top + DriverStatusLabel.Height + ScaleY(10);
  DriverButton.Width := ScaleX(150);
  DriverButton.Height := ScaleY(30);
  DriverButton.Caption := 'Install Driver';
  DriverButton.OnClick := @InstallDriverClick;

  UpdateDriverStatus;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = DriverPage.ID then
    UpdateDriverStatus;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (CurPageID = DriverPage.ID) and (not NeedsReboot) and (not CableInstalled) then
    Result := MsgBox('The virtual audio driver is not installed yet. Audio Enhancer will not work until it is installed.' + #13#10 + #13#10 +
                     'Continue without installing the driver?', mbConfirmation, MB_YESNO) = IDYES;
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo,
  MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
begin
  Result := MemoDirInfo;
  if MemoTasksInfo <> '' then
    Result := Result + NewLine + NewLine + MemoTasksInfo;
  Result := Result + NewLine + NewLine + 'Virtual audio driver:' + NewLine;
  if NeedsReboot then
    Result := Result + Space + 'Installed - a restart is required to finish.'
  else if CableInstalled then
    Result := Result + Space + 'Already installed.'
  else
    Result := Result + Space + 'NOT installed. Go Back and click "Install Driver", otherwise Audio Enhancer will not work.';
end;
