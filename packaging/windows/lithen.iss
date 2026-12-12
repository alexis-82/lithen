; Installazione classica di Lithen su Windows (Inno Setup 6), intorno al
; mini_installer di Chromium. Le pagine (lingua, benvenuto, licenza, collegamento
; sul desktop, fine con "Avvia Lithen") e la disinstallazione (unins000.exe in
; %LOCALAPPDATA%\<cartella>, conferma, avviso finale) sono di Inno Setup; file,
; registro e browser predefinito restano dell'installer di Chromium, che
; installa per l'utente in %LOCALAPPDATA%\<cartella>\Application.
; In "App installate" compare solo la voce di Inno Setup: quella di Chromium
; resta nel registro ma nascosta (SystemComponent), e torna visibile se la
; disinstallazione di Chromium non riesce.
;
; Compilato da scripts/package.sh con ISCC e le definizioni:
;   Nome, Cartella, Autori, Sito, Versione, Revisione, MiniInstaller, Licenza,
;   Icona, ImmagineGrande, ImmaginePiccola, Uscita, NomeFile
; File in UTF-8 con BOM: Inno Setup lo legge come UTF-8 solo con il BOM.

#define ChiaveDisinstallazione "Software\Microsoft\Windows\CurrentVersion\Uninstall"

[Setup]
AppId={#Nome}-Setup
AppName={#Nome}
AppVersion={#Versione}-{#Revisione}
AppVerName={#Nome} {#Versione}-{#Revisione}
AppPublisher={#Autori}
AppPublisherURL={#Sito}
AppSupportURL={#Sito}
VersionInfoVersion={#Versione}.{#Revisione}
VersionInfoProductName={#Nome}
VersionInfoProductVersion={#Versione}.{#Revisione}
VersionInfoCompany={#Autori}
VersionInfoDescription={#Nome} Setup
VersionInfoCopyright=Copyright 2026 {#Autori}
; Per l'utente, senza diritti di amministratore.
PrivilegesRequired=lowest
; La cartella è quella fissa dell'installer di Chromium; qui vanno solo i file
; della disinstallazione (unins000.exe), accanto ad Application e User Data.
DefaultDirName={localappdata}\{#Cartella}
DisableDirPage=yes
UsePreviousAppDir=no
DirExistsWarning=no
DisableProgramGroupPage=yes
DisableWelcomePage=no
UninstallDisplayName={#Nome}
UninstallDisplayIcon={app}\Application\lithen.exe
LicenseFile={#Licenza}
SetupIconFile={#Icona}
WizardStyle=modern
WizardImageFile={#ImmagineGrande}
WizardSmallImageFile={#ImmaginePiccola}
; Il mini_installer è già compresso (LZMA): ricomprimerlo non serve.
Compression=none
OutputDir={#Uscita}
OutputBaseFilename={#NomeFile}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
ShowLanguageDialog=auto
; Lithen aperto lo chiude PrepareToInstall, non il Restart Manager di Inno Setup
; (che guarda solo i file installati da Inno Setup, qui solo unins000.exe).
CloseApplications=no

[Languages]
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
it.Installazione=Installazione di {#Nome} in corso...
en.Installazione=Installing {#Nome}...
it.Errore=L'installazione di {#Nome} non è riuscita (codice %1).
en.Errore={#Nome} could not be installed (code %1).
it.VersionePiuRecente=È già installata una versione più recente di {#Nome}.
en.VersionePiuRecente=A newer version of {#Nome} is already installed.
it.EliminaDati=Vuoi eliminare anche i dati di navigazione di {#Nome} (preferiti, cronologia, password, impostazioni)?%n%nSe rispondi No restano sul computer e li ritrovi reinstallando {#Nome}.
en.EliminaDati=Do you also want to delete your {#Nome} browsing data (bookmarks, history, passwords, settings)?%n%nIf you answer No, they stay on this computer and you will find them again if you reinstall {#Nome}.
it.Disinstallazione=Rimozione di {#Nome} in corso...
en.Disinstallazione=Removing {#Nome}...
it.ChiudiLithen={#Nome} è aperto e va chiuso per completare l'installazione.%n%nAlla fine lo puoi riaprire con le stesse schede.
en.ChiudiLithen={#Nome} is open and must be closed to complete the installation.%n%nAt the end you can reopen it with the same tabs.
it.LithenAncoraAperto={#Nome} è ancora aperto.%n%nChiudilo (se {#Nome} chiede di confermare la chiusura delle schede, conferma), poi premi Riprova.
en.LithenAncoraAperto={#Nome} is still open.%n%nClose it (if {#Nome} asks you to confirm closing the tabs, confirm), then press Retry.
it.LithenAperto={#Nome} è ancora aperto. Chiudilo e avvia di nuovo l'installazione.
en.LithenAperto={#Nome} is still open. Close it and start the installation again.
it.ErroreDisinstallazione=Non è stato possibile rimuovere {#Nome} (codice %1).%n%nChiudi {#Nome} e riprova dalla voce {#Nome} in "App installate".
en.ErroreDisinstallazione={#Nome} could not be removed (code %1).%n%nClose {#Nome} and try again from the {#Nome} entry in "Installed apps".

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#MiniInstaller}"; DestDir: "{tmp}"; DestName: "lithen-installer.exe"; Flags: deleteafterinstall; AfterInstall: InstallaLithen

[Run]
Filename: "{app}\Application\lithen.exe"; Parameters: "{code:ParametriAvvio}"; Description: "{cm:LaunchProgram,{#Nome}}"; Flags: postinstall nowait skipifsilent

[Code]
const
  // Voce di Chromium in "App installate" (install_static::GetUninstallRegistryPath).
  ChiaveChromium = '{#ChiaveDisinstallazione}\{#Cartella}';
  // Voce di Inno Setup: AppId seguito da _is1.
  ChiaveInno = '{#ChiaveDisinstallazione}\{#Nome}-Setup_is1';

var
  // Lithen era aperto ed è stato chiuso: la pagina finale lo riapre con le schede.
  LithenChiuso: Boolean;

// Processi di questa installazione di Lithen (non di altre copie, come una build
// di sviluppo), dal percorso dell'eseguibile.
function ProcessiLithen(var Pid: String): Integer;
var
  Wmi, Servizio, Elenco: Variant;
  Percorso: String;
  I: Integer;
begin
  Result := 0;
  Pid := '';
  Percorso := ExpandConstant('{app}\Application\lithen.exe');
  StringChangeEx(Percorso, '\', '\\', True);
  StringChangeEx(Percorso, '''', '\''', True);
  try
    Wmi := CreateOleObject('WbemScripting.SWbemLocator');
    Servizio := Wmi.ConnectServer('.', 'root\CIMV2');
    Elenco := Servizio.ExecQuery('SELECT ProcessId FROM Win32_Process WHERE ExecutablePath = ''' + Percorso + '''');
    Result := Elenco.Count;
    for I := 0 to Result - 1 do
      Pid := Pid + ' /PID ' + IntToStr(Elenco.ItemIndex(I).ProcessId);
  except
    Log('WMI non disponibile: ' + GetExceptionMessage);
    Result := 0;
  end;
end;

// Attende fino a Secondi che i processi di Lithen finiscano; vero se non ce ne sono più.
function AttendiChiusura(Secondi: Integer): Boolean;
var
  Pid: String;
  Attesa: Integer;
begin
  Attesa := 0;
  while (ProcessiLithen(Pid) > 0) and (Attesa < Secondi * 2) do begin
    Sleep(500);
    Attesa := Attesa + 1;
  end;
  Result := ProcessiLithen(Pid) = 0;
end;

// L'installer di Chromium non può sostituire i file di una versione in uso: con la
// stessa versione di Chromium (cambia solo la revisione del fork) l'installazione
// fallirebbe. Lithen si chiude come dalla finestra (WM_CLOSE, senza /F), così salva
// la sessione. Con più schede Lithen chiede conferma: senza risposta resta aperto,
// e allora lo si chiede all'utente (Riprova); mai chiuso a forza.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Pid: String;
  Codice: Integer;
begin
  Result := '';
  if ProcessiLithen(Pid) = 0 then
    Exit;
  if not WizardSilent and
     (MsgBox(CustomMessage('ChiudiLithen'), mbConfirmation, MB_OKCANCEL) <> IDOK) then begin
    Result := CustomMessage('LithenAperto');
    Exit;
  end;
  Exec(ExpandConstant('{sys}\taskkill.exe'), Trim(Pid), '', SW_HIDE, ewWaitUntilTerminated, Codice);
  while not AttendiChiusura(15) do begin
    if WizardSilent or
       (MsgBox(CustomMessage('LithenAncoraAperto'), mbError, MB_RETRYCANCEL) <> IDRETRY) then begin
      Result := CustomMessage('LithenAperto');
      Exit;
    end;
  end;
  LithenChiuso := True;
end;

function ParametriAvvio(Valore: String): String;
begin
  if LithenChiuso then
    Result := '--restore-last-session'
  else
    Result := '';
end;

// Codici di uscita dell'installer di Chromium (chrome/installer/util/util_constants.h):
// 0 prima installazione, 1 riparata, 2 aggiornata, 3 già presente; 4 versione
// più recente già installata; 15 non installato; 19 disinstallato; 29
// disinstallato, serve un riavvio; gli altri sono errori.
procedure InstallaLithen;
var
  Preferenze, Desktop: String;
  Codice: Integer;
begin
  // Preferenze iniziali dell'installer di Chromium: collegamento sul desktop
  // secondo la scelta, niente avvio del browser (lo fa la pagina finale).
  // Negli aggiornamenti Chromium aggiorna solo i collegamenti che esistono.
  if WizardIsTaskSelected('desktopicon') then
    Desktop := 'false'
  else
    Desktop := 'true';
  Preferenze := ExpandConstant('{tmp}\preferenze-iniziali.json');
  if not SaveStringToFile(Preferenze,
      '{"distribution":{"do_not_create_desktop_shortcut":' + Desktop +
      ',"do_not_launch_chrome":true}}', False) then
    RaiseException(FmtMessage(CustomMessage('Errore'), ['json']));

  WizardForm.StatusLabel.Caption := CustomMessage('Installazione');
  WizardForm.ProgressGauge.Style := npbstMarquee;
  try
    if not Exec(ExpandConstant('{tmp}\lithen-installer.exe'),
        '--do-not-launch-chrome --installerdata="' + Preferenze + '"',
        '', SW_HIDE, ewWaitUntilTerminated, Codice) then
      RaiseException(FmtMessage(CustomMessage('Errore'), [SysErrorMessage(Codice)]));
  finally
    WizardForm.ProgressGauge.Style := npbstNormal;
    DeleteFile(Preferenze);
  end;
  if Codice = 4 then
    RaiseException(CustomMessage('VersionePiuRecente'));
  if Codice > 3 then
    RaiseException(FmtMessage(CustomMessage('Errore'), [IntToStr(Codice)]));

  // Una sola voce in "App installate": quella di Inno Setup.
  RegWriteDWordValue(HKCU, ChiaveChromium, 'SystemComponent', 1);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Dimensione: Cardinal;
begin
  // La voce di Inno Setup conterebbe solo unins000.exe: dimensione di Lithen
  // presa da quella di Chromium (in KB).
  if (CurStep = ssPostInstall) and
     RegQueryDWordValue(HKCU, ChiaveChromium, 'EstimatedSize', Dimensione) then
    RegWriteDWordValue(HKCU, ChiaveInno, 'EstimatedSize', Dimensione);
end;

procedure DisinstallaLithen;
var
  Comando, Programma, Parametri: String;
  Posizione, Codice: Integer;
begin
  // Comando di disinstallazione scritto da Chromium: "...\setup.exe" --uninstall ...
  if not RegQueryStringValue(HKCU, ChiaveChromium, 'UninstallString', Comando) then
    Exit;  // Chromium già rimosso: resta solo la parte di Inno Setup.
  Comando := Trim(Comando);
  if Copy(Comando, 1, 1) = '"' then begin
    Delete(Comando, 1, 1);
    Posizione := Pos('"', Comando);
    Programma := Copy(Comando, 1, Posizione - 1);
    Parametri := Trim(Copy(Comando, Posizione + 1, Length(Comando)));
  end else begin
    Posizione := Pos(' ', Comando + ' ');
    Programma := Copy(Comando, 1, Posizione - 1);
    Parametri := Trim(Copy(Comando, Posizione + 1, Length(Comando)));
  end;
  // Senza la finestra di Chromium: conferma e domanda sui dati sono di Inno Setup.
  // Con --force-uninstall Chromium chiude Lithen se è aperto.
  Parametri := Parametri + ' --force-uninstall';
  if not UninstallSilent and
     (MsgBox(CustomMessage('EliminaDati'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES) then
    Parametri := Parametri + ' --delete-profile';

  UninstallProgressForm.StatusLabel.Caption := CustomMessage('Disinstallazione');
  // Cartella di lavoro fuori dall'installazione: con quella predefinita
  // (la cartella di setup.exe) Chromium non riesce a eliminare
  // Application\<versione>\Installer e termina con il codice 20.
  if not Exec(Programma, Parametri, GetTempDir, SW_HIDE, ewWaitUntilTerminated, Codice) then
    Codice := -1;
  if (Codice <> 19) and (Codice <> 29) and (Codice <> 15) then begin
    // Lithen resta installato: torna visibile la voce di Chromium.
    RegDeleteValue(HKCU, ChiaveChromium, 'SystemComponent');
    MsgBox(FmtMessage(CustomMessage('ErroreDisinstallazione'), [IntToStr(Codice)]),
           mbError, MB_OK);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
    DisinstallaLithen;
end;
