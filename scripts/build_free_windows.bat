@echo off
setlocal EnableDelayedExpansion
chcp 65001 >nul

cd /d "%~dp0.."
if errorlevel 1 (
    echo [错误] 无法切换到项目根目录
    pause
    exit /b 1
)

set "PATH=D:\Tools\flutter\bin;D:\Tools\Git\cmd;%PATH%"
set "PUB_HOSTED_URL=https://pub.flutter-io.cn"
set "FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn"

where flutter >nul 2>&1
if errorlevel 1 (
    echo [错误] 未找到 flutter 命令，请确认 Flutter SDK 路径是否已加入 PATH。
    pause
    exit /b 1
)

if not exist "cores\sing-box.exe" (
    echo [错误] 缺少 cores\sing-box.exe，请先准备好 Windows 版 sing-box 内核。
    pause
    exit /b 1
)

if not exist "cores\rules\geosite-cn.srs" (
    echo [错误] 缺少 cores\rules\geosite-cn.srs 离线规则文件。
    pause
    exit /b 1
)

if not exist "cores\rules\geoip-cn.srs" (
    echo [错误] 缺少 cores\rules\geoip-cn.srs 离线规则文件。
    pause
    exit /b 1
)

set "INTERACTIVE=1"
set "APP_VERSION=%~1"
if not "%APP_VERSION%"=="" (
    set "INTERACTIVE=0"
) else (
    set "DEFAULT_VER=1.3.2"
    for /f "delims=" %%t in ('git tag --sort^=-v:refname 2^>nul') do (
        set "DEFAULT_VER=%%t"
        goto :got_tag
    )
    :got_tag
    if /i "!DEFAULT_VER:~0,1!"=="v" set "DEFAULT_VER=!DEFAULT_VER:~1!"
    echo.
    echo ========================================================
    echo   你追我呀 Proxy - Windows 免费版一键本地打包
    echo ========================================================
    echo.
    set "INPUT_VER="
    set /p "INPUT_VER=请输入本次版本号（直接回车默认 !DEFAULT_VER!）: "
    if "!INPUT_VER!"=="" (
        set "APP_VERSION=!DEFAULT_VER!"
    ) else (
        set "APP_VERSION=!INPUT_VER!"
    )
)

if /i "%APP_VERSION:~0,1%"=="v" set "APP_VERSION=%APP_VERSION:~1%"

echo.
echo [1/5] 开始构建 Windows 免费版 v%APP_VERSION% ...
echo       工作目录: %CD%
echo.

echo [2/5] 清理旧缓存 (flutter clean)...
call flutter clean
if errorlevel 1 goto :build_failed

echo.
echo [3/5] 拉取依赖 (flutter pub get)...
call flutter pub get
if errorlevel 1 goto :build_failed

echo.
echo [4/5] 编译 Windows Release 安装包...
call flutter build windows --release --dart-define=APP_VERSION=%APP_VERSION%
if errorlevel 1 goto :build_failed

set "RELEASE_DIR=%CD%\build\windows\x64\runner\Release"
if not exist "%RELEASE_DIR%\catchme_proxy.exe" (
    echo [错误] 未生成 %RELEASE_DIR%\catchme_proxy.exe
    goto :build_failed
)

echo.
echo [5/5] 注入 sing-box 内核、离线规则并打包 ZIP...
if not exist "%RELEASE_DIR%\cores\rules" mkdir "%RELEASE_DIR%\cores\rules"
copy /y "cores\sing-box.exe" "%RELEASE_DIR%\cores\sing-box.exe" >nul
if errorlevel 1 goto :build_failed
copy /y "cores\rules\*.srs" "%RELEASE_DIR%\cores\rules\" >nul
if errorlevel 1 goto :build_failed

set "DIST_DIR=%CD%\dist"
if not exist "%DIST_DIR%" mkdir "%DIST_DIR%"
set "PKG_SRC=%RELEASE_DIR%"
set "PKG_ZIP=%DIST_DIR%\CatchMeProxy-Windows-x64.zip"
set "PKG_VER_ZIP=%DIST_DIR%\CatchMeProxy-Windows-x64-v%APP_VERSION%.zip"

if exist "%PKG_ZIP%" del /f /q "%PKG_ZIP%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path ($env:PKG_SRC + '\*') -DestinationPath $env:PKG_ZIP -Force"
if errorlevel 1 goto :build_failed

copy /y "%PKG_ZIP%" "%PKG_VER_ZIP%" >nul
if errorlevel 1 goto :build_failed

echo.
echo ========================================================
echo   Windows 免费版 v%APP_VERSION% 打包完成
echo   运行目录: %RELEASE_DIR%\catchme_proxy.exe
echo   通用包体: %PKG_ZIP%
echo   版本留档: %PKG_VER_ZIP%
echo ========================================================
echo.
if "%INTERACTIVE%"=="1" pause
exit /b 0

:build_failed
echo.
echo [失败] 打包过程出现错误，请检查上方输出信息。
echo.
if "%INTERACTIVE%"=="1" pause
exit /b 1
