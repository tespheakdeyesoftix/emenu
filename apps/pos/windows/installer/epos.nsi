; Build with tool/build_windows_setup.ps1. Payloads are staged and verified there.
Unicode true
SetCompressor lzma
SetCompressorDictSize 16
AllowSkipFiles off
!ifndef CHECK_ONLY
!include "MUI2.nsh"
!endif
!include "WinVer.nsh"
!include "prerequisites.nsh"

Name "ePOS"
OutFile "${SETUP_FILE}"
BrandingText "ePOS"
CRCCheck on
ShowInstDetails show

!ifdef CHECK_ONLY
RequestExecutionLevel user
SilentInstall silent
Section
  Call CheckVCRuntime
  Call CheckWebViewRuntime
  WriteINIStr "${CHECK_REPORT}" "Requirements" "VCRequired" "$VCRequired"
  WriteINIStr "${CHECK_REPORT}" "Requirements" "WebViewRequired" "$WebViewRequired"
  WriteINIStr "${CHECK_REPORT}" "Requirements" "WebViewVersion" "$WebViewVersion"
SectionEnd
!else
RequestExecutionLevel admin
InstallDir "$PROGRAMFILES64\eMenu\ePOS"
InstallDirRegKey HKLM "Software\eMenu\ePOS" "InstallDir"
VIProductVersion "${APP_VERSION}"
VIAddVersionKey /LANG=1033 "ProductName" "ePOS Setup"
VIAddVersionKey /LANG=1033 "FileDescription" "ePOS offline installer"
VIAddVersionKey /LANG=1033 "FileVersion" "${APP_VERSION}"
VIAddVersionKey /LANG=1033 "ProductVersion" "${APP_VERSION}"
VIAddVersionKey /LANG=1033 "LegalCopyright" "Copyright (C) 2026 com.emenu"
Icon "..\runner\resources\app_icon.ico"
UninstallIcon "..\runner\resources\app_icon.ico"

!define APP_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\eMenu.ePOS"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "Setup installs ePOS and its Microsoft Visual C++ and WebView2 runtimes. All required installers are included; internet is not needed for installation.$\r$\n$\r$\nClose ePOS on this PC before continuing. Existing register data and settings in AppData are kept."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!define MUI_PAGE_CUSTOMFUNCTION_PRE CheckRunningPOS
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_TEXT "ePOS is installed. Open ePOS from the desktop or Start menu.$\r$\n$\r$\nUse your usual Windows account to retain access to its existing register data."
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "ePOS requires 64-bit Windows 10 or Windows 11." /SD IDOK
    SetErrorLevel 2
    Abort
  ${EndIf}
  ${IfNot} ${AtLeastWin10}
    MessageBox MB_OK|MB_ICONSTOP "ePOS requires Windows 10 or Windows 11." /SD IDOK
    SetErrorLevel 2
    Abort
  ${EndIf}
  SetRegView 64
  SetShellVarContext all
  ReadRegStr $0 HKLM "Software\eMenu\ePOS" "InstallDir"
  ${If} $0 != ""
    StrCpy $INSTDIR $0
  ${EndIf}
  ReadRegStr $0 HKLM "${APP_KEY}" "DisplayVersion"
  ${If} $0 != ""
    ${VersionCompare} "$0" "${APP_VERSION}" $1
    ${If} $1 == 1
      MessageBox MB_OK|MB_ICONSTOP "A newer ePOS version is installed. Use a matching or newer setup package." /SD IDOK
      SetErrorLevel 3
      Abort
    ${EndIf}
  ${EndIf}
FunctionEnd

Function CheckRunningPOS
  FindWindow $0 "FLUTTER_RUNNER_WIN32_WINDOW" "ePOS"
  FindWindow $1 "FLUTTER_RUNNER_WIN32_WINDOW" "eMenu POS"
  ${If} $0 != 0
  ${OrIf} $1 != 0
    MessageBox MB_OK|MB_ICONEXCLAMATION "Close ePOS on this PC, then run setup again. Setup will not force-close the store register." /SD IDOK
    SetErrorLevel 4
    Abort
  ${EndIf}
FunctionEnd

Section "ePOS" SEC_APP
  SectionIn RO
  Call CheckRunningPOS
  Call InstallPrerequisites
  SetOutPath "$INSTDIR"
  SetOverwrite on
  File /r "${PAYLOAD_DIR}\*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\ePOS"
  CreateShortCut "$SMPROGRAMS\ePOS\ePOS.lnk" "$INSTDIR\emenu_pos.exe" "" "$INSTDIR\emenu_pos.exe"
  CreateShortCut "$SMPROGRAMS\ePOS\Uninstall.lnk" "$INSTDIR\Uninstall.exe"
  CreateShortCut "$DESKTOP\ePOS.lnk" "$INSTDIR\emenu_pos.exe" "" "$INSTDIR\emenu_pos.exe"
  WriteRegStr HKLM "Software\eMenu\ePOS" "InstallDir" "$INSTDIR"
  WriteRegStr HKLM "${APP_KEY}" "DisplayName" "ePOS"
  WriteRegStr HKLM "${APP_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKLM "${APP_KEY}" "Publisher" "com.emenu"
  WriteRegStr HKLM "${APP_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${APP_KEY}" "DisplayIcon" "$INSTDIR\emenu_pos.exe"
  WriteRegStr HKLM "${APP_KEY}" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
  WriteRegStr HKLM "${APP_KEY}" "QuietUninstallString" '$\"$INSTDIR\Uninstall.exe$\" /S'
  WriteRegDWORD HKLM "${APP_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${APP_KEY}" "NoRepair" 1
SectionEnd

Function .onInstSuccess
  SetErrorLevel 0
  IfRebootFlag 0 done
  SetErrorLevel 3010
done:
FunctionEnd

Function un.onInit
  SetRegView 64
  SetShellVarContext all
  FindWindow $0 "FLUTTER_RUNNER_WIN32_WINDOW" "ePOS"
  FindWindow $1 "FLUTTER_RUNNER_WIN32_WINDOW" "eMenu POS"
  ${If} $0 != 0
  ${OrIf} $1 != 0
    MessageBox MB_OK|MB_ICONEXCLAMATION "Close ePOS before uninstalling." /SD IDOK
    SetErrorLevel 4
    Abort
  ${EndIf}
FunctionEnd

Section "Uninstall"
  ; Exact packaged files only. Never recursively delete a chosen install folder.
  ; Unknown files, AppData, credentials, and shared Microsoft runtimes are kept.
  !include "${UNINSTALL_INCLUDE}"
  Delete "$DESKTOP\ePOS.lnk"
  Delete "$SMPROGRAMS\ePOS\ePOS.lnk"
  Delete "$SMPROGRAMS\ePOS\Uninstall.lnk"
  RMDir "$SMPROGRAMS\ePOS"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKLM "${APP_KEY}"
  DeleteRegKey HKLM "Software\eMenu\ePOS"
SectionEnd
!endif
