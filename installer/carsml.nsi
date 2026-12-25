; Bộ cài và bộ gỡ của CarSML cho Windows. Dựng bằng `make_setup` trong scripts/package/stage.sh, thử bằng scripts/test-installer.sh.
; Lý do của từng lựa chọn: DECISIONS.md, mục "Bộ cài và bộ gỡ".
;
; Nguyên tắc: chỉ xóa file có tên trong CarSML-files.txt (đi kèm gói, bộ tự cập nhật thay theo bản mới) và thư mục rỗng còn lại. Không có lệnh
; xóa đệ quy nào chạm tới thư mục cài, vì người chơi được chọn thư mục và có thể để file riêng ở đó.
;
; Cài lặng:  CarSML-vX.Y.Z-Setup.exe /S [/NODESKTOP] [/NOSTARTMENU] [/D=C:\thư mục]     /D đứng cuối, không có dấu nháy
; Gỡ lặng:   CarSML-go-cai-dat.exe /S [/XOADULIEU]                                       không có /XOADULIEU thì giữ chuyến đi và cài đặt
; Mã thoát:  0 xong, 1 người dùng hủy, 2 lỗi giữa chừng, 3 thư mục không dùng được, 4 game đang chạy, 5 thiếu chỗ trống, 6 đã có bản mới hơn,
;            7 Windows không hỗ trợ
;
; Tham số khi dựng: VERSION, STAGE (thư mục có nội dung gói), OUT, ART (thư mục có hai hình), TOP (file .nsh sinh ra, gọi
; CheckTop cho từng mục ở tầng ngoài của gói).

Unicode true
!include MUI2.nsh
!include LogicLib.nsh
!include FileFunc.nsh
!include WordFunc.nsh
!include WinVer.nsh
!include x64.nsh

!define LIST "CarSML-files.txt"
!define UNINSTALLER "CarSML-go-cai-dat.exe"
!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\CarSML"
!define DEFAULT_DIR "$LOCALAPPDATA\Programs\CarSML"
; Godot đặt user:// ở đây (config/custom_user_dir_name trong project.godot).
!define DATA_DIR "$APPDATA\CarSML"

Name "CarSML"
Caption "Cài đặt CarSML ${VERSION}"
UninstallCaption "Gỡ CarSML"
BrandingText "CarSML ${VERSION}, bộ cài chưa được ký số"
OutFile "${OUT}"
InstallDir "${DEFAULT_DIR}"
RequestExecutionLevel user
ManifestDPIAware true
CRCCheck force
AllowSkipFiles off
ShowInstDetails nevershow
ShowUninstDetails nevershow
; Hai file nặng nhất hầu như đã nén sẵn: LZMA chậm hơn nhiều lần mà nhỏ hơn không đáng kể (số đo ở DECISIONS.md).
SetCompressor zlib

VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=1066 "ProductName" "CarSML"
VIAddVersionKey /LANG=1066 "CompanyName" "CarSML"
VIAddVersionKey /LANG=1066 "FileDescription" "Bộ cài CarSML (chưa ký số)"
VIAddVersionKey /LANG=1066 "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=1066 "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=1066 "LegalCopyright" "CarSML"

; Bản đang cài, rỗng là chưa có.
Var OldVersion
Var Welcome
Var Error
Var ErrorCode

!define MUI_ABORTWARNING
!define MUI_WELCOMEFINISHPAGE_BITMAP "${ART}/welcome.bmp"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "${ART}/header.bmp"
!define MUI_HEADERIMAGE_UNBITMAP "${ART}/header.bmp"
!define MUI_WELCOMEPAGE_TEXT "$Welcome"
!insertmacro MUI_PAGE_WELCOME
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipDirectory
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE LeaveDirectory
!define MUI_DIRECTORYPAGE_TEXT_TOP "Chọn nơi cài game; ổ nào cũng được, miễn là bạn có quyền ghi. Không cần quyền quản trị."
!insertmacro MUI_PAGE_DIRECTORY
!define MUI_COMPONENTSPAGE_NODESC
!define MUI_COMPONENTSPAGE_TEXT_TOP "Bỏ chọn lối tắt mà bạn không cần."
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\CarSML.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Mở CarSML"
!insertmacro MUI_PAGE_FINISH

!define MUI_UNCONFIRMPAGE_TEXT_TOP "CarSML sẽ được gỡ khỏi thư mục sau. Chỉ file của game bị xóa; file khác trong thư mục đó được giữ nguyên."
!insertmacro MUI_UNPAGE_CONFIRM
!define MUI_COMPONENTSPAGE_TEXT_TOP "Chuyến đi và cài đặt được giữ lại cho lần cài sau. Muốn xóa luôn thì đánh dấu ô thứ hai; bản CarSML giải nén từ ZIP trên máy này cũng dùng chung dữ liệu đó."
!define MUI_PAGE_CUSTOMFUNCTION_SHOW un.HideSpace
!insertmacro MUI_UNPAGE_COMPONENTS
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "Vietnamese"

; --- Dùng chung cho bộ cài và bộ gỡ

!macro SHARED un
; Xóa các file ghi trong danh sách $R0 (đường dẫn tương đối) dưới thư mục $R1, rồi các thư mục cha nếu đã rỗng. Chính file danh sách thì chừa lại,
; bên gọi xóa sau cùng để lỡ bị ngắt vẫn chạy lại được.
; Dòng nào có thể trỏ ra ngoài $R1 hay khớp nhiều file (ổ đĩa, "..", ký tự đại diện) thì bỏ qua.
Function ${un}RemoveListed
	ClearErrors
	FileOpen $R2 $R0 r
	${If} ${Errors}
		Return
	${EndIf}
	${Do}
		ClearErrors
		FileRead $R2 $R3
		${If} ${Errors}
			${ExitDo}
		${EndIf}
		; Bỏ xuống dòng ở cuối.
		${Do}
			StrCpy $R4 $R3 1 -1
			${If} $R4 == "$\r"
			${OrIf} $R4 == "$\n"
				StrCpy $R3 $R3 -1
			${Else}
				${ExitDo}
			${EndIf}
		${Loop}
		StrCpy $R4 $R3 1
		${If} $R3 == ""
		${OrIf} $R3 == "${LIST}"
		${OrIf} $R4 == "\"
			${Continue}
		${EndIf}
		; $R6: 1 là dòng không an toàn.
		StrCpy $R5 0
		StrCpy $R6 0
		${Do}
			StrCpy $R4 $R3 1 $R5
			${If} $R4 == ""
				${ExitDo}
			${EndIf}
			StrCpy $R7 $R3 2 $R5
			${If} $R4 == ":"
			${OrIf} $R4 == "*"
			${OrIf} $R4 == "?"
			${OrIf} $R4 == "/"
			${OrIf} $R7 == ".."
				StrCpy $R6 1
				${ExitDo}
			${EndIf}
			IntOp $R5 $R5 + 1
		${Loop}
		${If} $R6 = 1
			${Continue}
		${EndIf}
		Delete "$R1\$R3"
		; Từng thư mục cha, từ trong ra: RMDir không có /r chỉ xóa được thư mục rỗng.
		${Do}
			${GetParent} "$R3" $R3
			${If} $R3 == ""
				${ExitDo}
			${EndIf}
			RMDir "$R1\$R3"
		${Loop}
	${Loop}
	FileClose $R2
FunctionEnd

; Thư mục tạm của bộ tự cập nhật (crates/core/src/update/install.rs), khi lần cập nhật cuối bị ngắt hoặc game chưa mở lại để dọn.
; Chỉ đụng vào khi có dấu nhận biết của game, và cũng chỉ xóa theo tên.
Function ${un}RemoveStaging
	${IfNot} ${FileExists} "$INSTDIR\update-tmp\carsml-update.txt"
		Return
	${EndIf}
	; Ba danh sách: bản đang dùng, bản mới chưa kịp vào chỗ, bản cũ đã dời ra.
	StrCpy $R8 0
	${Do}
		IntOp $R8 $R8 + 1
		${If} $R8 = 1
			StrCpy $R0 "$PLUGINSDIR\installed.txt"
		${ElseIf} $R8 = 2
			StrCpy $R0 "$INSTDIR\update-tmp\new\${LIST}"
		${ElseIf} $R8 = 3
			StrCpy $R0 "$INSTDIR\update-tmp\old\${LIST}"
		${Else}
			${ExitDo}
		${EndIf}
		StrCpy $R1 "$INSTDIR\update-tmp\new"
		Call ${un}RemoveListed
		StrCpy $R1 "$INSTDIR\update-tmp\old"
		Call ${un}RemoveListed
	${Loop}
	Delete "$INSTDIR\update-tmp\new\${LIST}"
	Delete "$INSTDIR\update-tmp\old\${LIST}"
	RMDir "$INSTDIR\update-tmp\new"
	RMDir "$INSTDIR\update-tmp\old"
	Delete "$INSTDIR\update-tmp\placed-*"
	Delete "$INSTDIR\update-tmp\download.zip"
	Delete "$INSTDIR\update-tmp\files.txt"
	Delete "$INSTDIR\update-tmp\running.lock"
	Delete "$INSTDIR\update-tmp\apply.cmd"
	Delete "$INSTDIR\update-tmp\state.txt"
	Delete "$INSTDIR\update-tmp\${LIST}"
	; Dấu nhận biết xóa sau cùng, và chỉ khi không còn gì khác.
	Delete "$INSTDIR\update-tmp\carsml-update.txt"
	RMDir "$INSTDIR\update-tmp"
FunctionEnd

; Danh sách đang có trong thư mục cài -> $PLUGINSDIR\installed.txt. Mất danh sách thì dùng bản đóng sẵn trong bộ cài, bộ gỡ.
Function ${un}ReadList
	InitPluginsDir
	SetOutPath $PLUGINSDIR
	File "/oname=$PLUGINSDIR\installed.txt" "${STAGE}/${LIST}"
	${If} ${FileExists} "$INSTDIR\${LIST}"
		System::Call 'kernel32::CopyFileW(w "$INSTDIR\${LIST}", w "$PLUGINSDIR\installed.txt", i 0)'
	${EndIf}
FunctionEnd

; Windows không cho mở exe đang chạy để ghi. Người chơi đóng game rồi bấm Thử lại; chạy lặng thì thoát với mã 4.
Function ${un}StopIfRunning
	${Do}
		${IfNot} ${FileExists} "$INSTDIR\CarSML.exe"
			Return
		${EndIf}
		ClearErrors
		FileOpen $R0 "$INSTDIR\CarSML.exe" a
		${IfNot} ${Errors}
			FileClose $R0
			Return
		${EndIf}
		MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "CarSML đang chạy, hoặc file của game đang bị chương trình khác giữ. Hãy đóng game rồi bấm Retry (Thử lại)." /SD IDCANCEL IDRETRY +3
		SetErrorLevel 4
		Quit
	${Loop}
FunctionEnd

Function ${un}RemoveShortcuts
	; Chỉ xóa lối tắt mà bộ cài đã tạo.
	ReadRegDWORD $R0 HKCU "${KEY}" "DesktopShortcut"
	${If} $R0 = 1
		Delete "$DESKTOP\CarSML.lnk"
	${EndIf}
	ReadRegDWORD $R0 HKCU "${KEY}" "StartMenuShortcut"
	${If} $R0 = 1
		Delete "$SMPROGRAMS\CarSML.lnk"
	${EndIf}
FunctionEnd

; Gỡ mọi thứ bộ cài đã đặt vào máy, trừ dữ liệu người chơi.
Function ${un}RemoveGame
	Call ${un}ReadList
	; Đứng trong thư mục cài thì Windows không cho xóa nó.
	SetOutPath $TEMP
	Call ${un}RemoveStaging
	StrCpy $R0 "$PLUGINSDIR\installed.txt"
	StrCpy $R1 $INSTDIR
	Call ${un}RemoveListed
	; Người chơi đã dời cả thư mục đi nơi khác, hay có bản cài khác, thì mục trong Apps không phải của bản này.
	ReadRegStr $R0 HKCU "${KEY}" "InstallLocation"
	${If} $R0 == $INSTDIR
	${OrIfNot} ${FileExists} "$R0\${LIST}"
		Call ${un}RemoveShortcuts
		DeleteRegKey HKCU "${KEY}"
	${EndIf}
	Delete "$INSTDIR\${UNINSTALLER}"
	Delete "$INSTDIR\${LIST}"
	RMDir "$INSTDIR"
FunctionEnd
!macroend
!insertmacro SHARED ""
!insertmacro SHARED "un."

; --- Bộ cài

Function .onInit
	SetShellVarContext current
	StrCpy $OldVersion ""
	${IfNot} ${RunningX64}
	${OrIfNot} ${AtLeastWin10}
		MessageBox MB_OK|MB_ICONSTOP "CarSML cần Windows 10 hoặc 11, bản 64 bit." /SD IDOK
		SetErrorLevel 7
		Quit
	${EndIf}
	System::Call 'kernel32::CreateMutexW(p 0, i 0, w "CarSML-Setup") ?e'
	Pop $0
	${If} $0 = 183
		MessageBox MB_OK|MB_ICONEXCLAMATION "Bộ cài CarSML đang mở ở cửa sổ khác." /SD IDOK
		SetErrorLevel 2
		Quit
	${EndIf}

	StrCpy $Welcome "Bộ cài này đặt CarSML ${VERSION} vào máy cho riêng tài khoản của bạn, không cần quyền quản trị.$\r$\n$\r$\nBộ cài chưa được ký số nên Windows có thể cảnh báo. Chỉ dùng file tải từ trang phát hành chính thức của CarSML.$\r$\n$\r$\nBấm Tiến để tiếp tục."
	ReadRegStr $0 HKCU "${KEY}" "InstallLocation"
	${If} $0 != ""
	${AndIf} ${FileExists} "$0\${LIST}"
		; Người chạy lặng chỉ một thư mục khác: hai bản cài thì bản cũ sẽ mất mục gỡ.
		${If} $INSTDIR != "${DEFAULT_DIR}"
		${AndIf} $INSTDIR != $0
			MessageBox MB_OK|MB_ICONSTOP "CarSML đang được cài ở $0. Muốn đổi thư mục thì gỡ bản đó trước, chuyến đi và cài đặt vẫn được giữ." /SD IDOK
			SetErrorLevel 3
			Quit
		${EndIf}
		StrCpy $INSTDIR $0
		ReadRegStr $OldVersion HKCU "${KEY}" "DisplayVersion"
		StrCpy $Welcome "Máy đang có CarSML $OldVersion ở:$\r$\n$INSTDIR$\r$\n$\r$\nBộ cài sẽ thay bằng bản ${VERSION} ngay tại đó. Chuyến đi, cài đặt và phím đã gán được giữ nguyên.$\r$\n$\r$\nBộ cài chưa được ký số. Chỉ dùng file tải từ trang phát hành chính thức của CarSML.$\r$\n$\r$\nHãy đóng game rồi bấm Tiến."
		${VersionCompare} "$OldVersion" "${VERSION}" $1
		${If} $1 = 1
			MessageBox MB_YESNO|MB_DEFBUTTON2|MB_ICONQUESTION "Máy đang có bản mới hơn ($OldVersion). Thay bằng bản ${VERSION} thì chuyến đi do bản mới lưu có thể không mở được. Vẫn tiếp tục?" /SD IDNO IDYES +3
			SetErrorLevel 6
			Quit
		${EndIf}
	${EndIf}
	Call ReadChoices
	; Cài lặng không qua màn hình chọn thư mục.
	${If} ${Silent}
		Call CheckTarget
		${If} $Error != ""
			SetErrorLevel $ErrorCode
			Quit
		${EndIf}
	${EndIf}
FunctionEnd

; Nâng cấp thì ở nguyên thư mục cũ.
Function SkipDirectory
	${If} $OldVersion != ""
		Abort
	${EndIf}
FunctionEnd

Function LeaveDirectory
	Call CheckTarget
	${If} $Error != ""
		MessageBox MB_OK|MB_ICONEXCLAMATION $Error
		Abort
	${EndIf}
FunctionEnd

!macro CheckTop name
	${If} $Error == ""
	${AndIf} ${FileExists} "$INSTDIR\${name}"
		StrCpy $ErrorCode 3
		StrCpy $Error "Thư mục này đã có “${name}” không phải do bộ cài CarSML đặt vào, cài vào đây sẽ ghi đè lên nó. Hãy chọn thư mục khác, ví dụ thêm \CarSML ở cuối."
	${EndIf}
!macroend

; Thư mục đã chọn dùng được không: $Error rỗng là được, không thì là câu báo cho người chơi.
Function CheckTarget
	StrCpy $Error ""
	; Gỡ kèm xóa dữ liệu sẽ xóa cả thư mục dữ liệu, nên game không được nằm trong đó.
	StrLen $0 "${DATA_DIR}\"
	StrCpy $1 "$INSTDIR\" $0
	${If} $1 == "${DATA_DIR}\"
		StrCpy $ErrorCode 3
		StrCpy $Error "Đây là nơi game lưu chuyến đi và cài đặt. Hãy chọn thư mục khác."
		Return
	${EndIf}
	; Có danh sách file nghĩa là thư mục đang chứa CarSML, cài đè lên là nâng cấp.
	${IfNot} ${FileExists} "$INSTDIR\${LIST}"
		!include "${TOP}"
		!insertmacro CheckTop "${UNINSTALLER}"
		!insertmacro CheckTop "update-tmp"
		${If} $Error != ""
			Return
		${EndIf}
	${EndIf}

	; Thư mục gần nhất đã có trên đĩa: xin ghi thử và hỏi chỗ trống ở đó, chưa tạo gì cả.
	StrCpy $0 $INSTDIR
	${DoUntil} ${FileExists} "$0\*.*"
		${GetParent} "$0" $0
		${If} $0 == ""
			StrCpy $ErrorCode 3
			StrCpy $Error "Không có ổ đĩa này. Hãy chọn thư mục khác."
			Return
		${EndIf}
	${Loop}
	ClearErrors
	GetTempFileName $1 $0
	${If} ${Errors}
		StrCpy $ErrorCode 3
		StrCpy $Error "Bạn không có quyền ghi vào thư mục này. Hãy chọn thư mục khác; đừng chọn Program Files, vì ở đó game cũng không tự cập nhật được."
		Return
	${EndIf}
	Delete $1

	SectionGetSize 0 $2
	IntOp $2 $2 / 1024
	IntOp $2 $2 + 1
	System::Call 'kernel32::GetDiskFreeSpaceExW(w "$0\", *l .r3, p 0, p 0) i .r4'
	${If} $4 <> 0
		System::Int64Op $3 / 1048576
		Pop $3
		${If} $3 < $2
			StrCpy $ErrorCode 5
			StrCpy $Error "Ổ đĩa không đủ chỗ: cần $2 MB, còn trống $3 MB. Hãy chọn ổ khác hoặc dọn bớt."
		${EndIf}
	${EndIf}
FunctionEnd

Section "CarSML (bắt buộc)" SecGame
	SectionIn RO
	Call StopIfRunning
	Call ReadList
	; Danh sách mới vào trước tiên: từ đây trở đi dù bị ngắt lúc nào cũng cài lại hay gỡ được.
	SetOutPath $INSTDIR
	SetOverwrite on
	File "${STAGE}/${LIST}"
	WriteUninstaller "$INSTDIR\${UNINSTALLER}"
	WriteRegStr HKCU "${KEY}" "DisplayName" "CarSML"
	WriteRegStr HKCU "${KEY}" "DisplayVersion" "${VERSION}"
	WriteRegStr HKCU "${KEY}" "Publisher" "CarSML"
	WriteRegStr HKCU "${KEY}" "DisplayIcon" "$INSTDIR\CarSML.exe"
	WriteRegStr HKCU "${KEY}" "InstallLocation" "$INSTDIR"
	WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\${UNINSTALLER}"'
	WriteRegStr HKCU "${KEY}" "QuietUninstallString" '"$INSTDIR\${UNINSTALLER}" /S'
	SectionGetSize ${SecGame} $0
	WriteRegDWORD HKCU "${KEY}" "EstimatedSize" $0
	WriteRegDWORD HKCU "${KEY}" "NoModify" 1
	WriteRegDWORD HKCU "${KEY}" "NoRepair" 1
	; Thư mục đang có CarSML: bỏ file của bản cũ trước, để file mà bản mới không còn dùng không nằm lại.
	Call RemoveStaging
	StrCpy $R0 "$PLUGINSDIR\installed.txt"
	StrCpy $R1 $INSTDIR
	Call RemoveListed
	ClearErrors
	SetOutPath $INSTDIR
	File /r "${STAGE}/*"
	${If} ${Errors}
		Abort "Không ghi được file của game."
	${EndIf}
SectionEnd

Section "Lối tắt trên Desktop" SecDesktop
	SetOutPath $INSTDIR
	CreateShortcut "$DESKTOP\CarSML.lnk" "$INSTDIR\CarSML.exe"
	WriteRegDWORD HKCU "${KEY}" "DesktopShortcut" 1
SectionEnd

Section "Lối tắt trong Start Menu" SecStartMenu
	SetOutPath $INSTDIR
	CreateShortcut "$SMPROGRAMS\CarSML.lnk" "$INSTDIR\CarSML.exe"
	WriteRegDWORD HKCU "${KEY}" "StartMenuShortcut" 1
SectionEnd

; Cài đè mà bỏ chọn một lối tắt bộ cài từng tạo thì lối tắt đó mất.
Section "-"
	${IfNot} ${SectionIsSelected} ${SecDesktop}
		ReadRegDWORD $0 HKCU "${KEY}" "DesktopShortcut"
		${If} $0 = 1
			Delete "$DESKTOP\CarSML.lnk"
		${EndIf}
		WriteRegDWORD HKCU "${KEY}" "DesktopShortcut" 0
	${EndIf}
	${IfNot} ${SectionIsSelected} ${SecStartMenu}
		ReadRegDWORD $0 HKCU "${KEY}" "StartMenuShortcut"
		${If} $0 = 1
			Delete "$SMPROGRAMS\CarSML.lnk"
		${EndIf}
		WriteRegDWORD HKCU "${KEY}" "StartMenuShortcut" 0
	${EndIf}
SectionEnd

; Lối tắt chọn sẵn cả hai; cài đè thì theo lần trước; /NODESKTOP, /NOSTARTMENU thì bỏ.
Function ReadChoices
	${GetParameters} $0
	StrCpy $1 1
	StrCpy $2 1
	${If} $OldVersion != ""
		ReadRegDWORD $1 HKCU "${KEY}" "DesktopShortcut"
		ReadRegDWORD $2 HKCU "${KEY}" "StartMenuShortcut"
	${EndIf}
	ClearErrors
	${GetOptions} $0 "/NODESKTOP" $3
	${IfNot} ${Errors}
		StrCpy $1 0
	${EndIf}
	ClearErrors
	${GetOptions} $0 "/NOSTARTMENU" $3
	${IfNot} ${Errors}
		StrCpy $2 0
	${EndIf}
	${If} $1 <> 1
		!insertmacro UnselectSection ${SecDesktop}
	${EndIf}
	${If} $2 <> 1
		!insertmacro UnselectSection ${SecStartMenu}
	${EndIf}
	ClearErrors
FunctionEnd

; Lần cài đầu hỏng giữa chừng (đầy đĩa, mất quyền ghi) thì dọn sạch. Nâng cấp hỏng thì để đó, chạy lại bộ cài là xong.
Function .onInstFailed
	${If} $OldVersion == ""
		Call RemoveGame
	${EndIf}
	MessageBox MB_OK|MB_ICONSTOP "Cài đặt không xong. Hãy kiểm tra chỗ trống của ổ đĩa rồi chạy lại bộ cài." /SD IDOK
	SetErrorLevel 2
FunctionEnd

; --- Bộ gỡ

Section "un.CarSML (bắt buộc)" UnGame
	SectionIn RO
	Call un.StopIfRunning
	Call un.RemoveGame
SectionEnd

Section /o "un.Xóa cả chuyến đi, cài đặt và phím đã lưu" UnData
	; Bản cài nằm trong thư mục dữ liệu (chép tay vào đó) thì không xóa đệ quy.
	StrLen $0 "${DATA_DIR}\"
	StrCpy $1 "$INSTDIR\" $0
	${If} $1 != "${DATA_DIR}\"
		Push "${DATA_DIR}"
		Call un.RemoveTree
	${EndIf}
SectionEnd

; Xóa cả cây thư mục trên stack; chỉ dùng cho thư mục dữ liệu mà chính game tạo ra. Gặp liên kết (junction, symlink) thì chỉ bỏ liên kết, không
; đi vào nơi nó trỏ tới; RMDir /r của NSIS thì đi vào.
Function un.RemoveTree
	Exch $R0
	Push $R1
	Push $R2
	Push $R3
	System::Call 'kernel32::GetFileAttributesW(w R0) i .R3'
	${If} $R3 <> -1
		IntOp $R3 $R3 & 0x400
		${If} $R3 = 0
			FindFirst $R1 $R2 "$R0\*"
			${DoWhile} $R2 != ""
				${If} $R2 != "."
				${AndIf} $R2 != ".."
					${If} ${FileExists} "$R0\$R2\*.*"
						Push "$R0\$R2"
						Call un.RemoveTree
					${Else}
						Delete "$R0\$R2"
					${EndIf}
				${EndIf}
				FindNext $R1 $R2
			${Loop}
			FindClose $R1
		${EndIf}
		RMDir "$R0"
	${EndIf}
	Pop $R3
	Pop $R2
	Pop $R1
	Pop $R0
FunctionEnd

; "Dung lượng yêu cầu: 0.0 KB" vô nghĩa khi gỡ.
Function un.HideSpace
	ShowWindow $mui.ComponentsPage.SpaceRequired ${SW_HIDE}
FunctionEnd

Function un.onInit
	SetShellVarContext current
	; Bộ gỡ bị chép ra chỗ khác thì $INSTDIR không phải thư mục game: không đoán, không xóa.
	${IfNot} ${FileExists} "$INSTDIR\${LIST}"
	${AndIfNot} ${FileExists} "$INSTDIR\carsml_godot.dll"
		MessageBox MB_OK|MB_ICONSTOP "Không thấy CarSML trong $INSTDIR nên bộ gỡ không xóa gì. Hãy gỡ từ mục Apps của Windows." /SD IDOK
		SetErrorLevel 3
		Quit
	${EndIf}
	${GetParameters} $0
	ClearErrors
	${GetOptions} $0 "/XOADULIEU" $1
	${IfNot} ${Errors}
		!insertmacro SelectSection ${UnData}
	${EndIf}
	ClearErrors
FunctionEnd
