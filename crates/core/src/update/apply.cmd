@echo off
rem Thay ban cu bang ban moi sau khi CarSML thoat, roi mo lai game. Game tao file nay luc cap nhat.
rem Chi dung duong dan tuong doi nen chay duoc trong thu muc co dau, khoang trang hay ky tu dac biet.
rem Moi buoc la doi ten trong cung o dia; loi giua chung thi tra lai ban cu.
setlocal
cd /d "%~dp0.."
set "S=update-tmp"
set "NEW=%S%\new"
set "OLD=%S%\old"

rem Game giu running.lock toi khi thoat han, xoa duoc file nay la game da thoat.
set /a N=0
:wait
del /f /q "%S%\running.lock" >nul 2>nul
if not exist "%S%\running.lock" goto swap
set /a N+=1
if %N% geq 60 goto still_running
ping -n 2 127.0.0.1 >nul 2>nul
goto wait

:still_running
>"%S%\state.txt" echo still_running
exit /b 1

:swap
>"%S%\state.txt" echo swapping
md "%OLD%"
for /f "usebackq delims=" %%F in ("%S%\files.txt") do call :replace "%%F" || goto rollback
>"%S%\state.txt" echo ok
goto open

:rollback
set BAD=
for /f "usebackq delims=" %%F in ("%S%\files.txt") do call :restore "%%F" || set BAD=1
if defined BAD goto broken
>"%S%\state.txt" echo rolled_back
goto open

:broken
>"%S%\state.txt" echo broken

:open
start "" ".\CarSML.exe" %*
exit /b 0

:replace
if exist "%~1" call :mv "%~1" "%OLD%\%~1" || exit /b 1
call :mv "%NEW%\%~1" "%~1" || exit /b 1
>"%S%\placed-%~1" echo 1
exit /b 0

rem Chi dua ra nhung file moi da vao cho (co dau placed-), roi tra file cu ve. File chua dung toi thi de yen.
:restore
if exist "%S%\placed-%~1" if exist "%~1" call :mv "%~1" "%NEW%\%~1" || exit /b 1
if exist "%OLD%\%~1" call :mv "%OLD%\%~1" "%~1" || exit /b 1
exit /b 0

rem Chuong trinh diet virus co the giu file moi vai giay nen thu lai.
:mv
if not exist "%~1" exit /b 1
set /a M=0
:mv_try
move /y "%~1" "%~2" >nul 2>nul
if not exist "%~1" if exist "%~2" exit /b 0
set /a M+=1
if %M% geq 10 exit /b 1
ping -n 2 127.0.0.1 >nul 2>nul
goto mv_try
