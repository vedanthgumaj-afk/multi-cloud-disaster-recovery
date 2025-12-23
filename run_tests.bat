@echo off
REM Multi-Cloud DR - Automated Local Testing Script for Windows

echo ============================================================
echo Multi-Cloud Disaster Recovery System - Local Test Runner
echo ============================================================
echo.

REM Check if Python is installed
python --version >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Python is not installed or not in PATH
    echo Please install Python 3.9+ from https://www.python.org/downloads/
    pause
    exit /b 1
)

echo [OK] Python is installed
python --version
echo.

REM Check if virtual environment exists
if not exist "venv\Scripts\activate.bat" (
    echo [INFO] Creating virtual environment...
    python -m venv venv
    if errorlevel 1 (
        echo [ERROR] Failed to create virtual environment
        pause
        exit /b 1
    )
    echo [OK] Virtual environment created
) else (
    echo [OK] Virtual environment already exists
)
echo.

REM Activate virtual environment
echo [INFO] Activating virtual environment...
call venv\Scripts\activate.bat
echo.

REM Check if dependencies are installed
if not exist "python\requirements.txt" (
    echo [ERROR] python\requirements.txt not found
    pause
    exit /b 1
)

echo [INFO] Installing/updating dependencies...
cd python
pip install -q -r requirements.txt
if errorlevel 1 (
    echo [ERROR] Failed to install dependencies
    cd ..
    pause
    exit /b 1
)
cd ..
echo [OK] Dependencies installed
echo.

REM Check if .env file exists
if not exist "python\.env" (
    echo [INFO] Creating .env file from template...
    copy python\.env.example python\.env >nul
    echo [OK] .env file created
) else (
    echo [OK] .env file exists
)
echo.

REM Run tests
echo [INFO] Running local tests...
echo.
python test_local.py

if errorlevel 1 (
    echo.
    echo ============================================================
    echo [FAILED] Some tests failed
    echo ============================================================
    echo.
    echo Troubleshooting steps:
    echo 1. Check that all dependencies installed correctly
    echo 2. Verify python\.env file exists
    echo 3. Make sure you're using Python 3.9+
    echo.
    pause
    exit /b 1
) else (
    echo.
    echo ============================================================
    echo [SUCCESS] All tests passed!
    echo ============================================================
    echo.
    echo The system is ready for deployment.
    echo.
    echo Next steps:
    echo   1. Review documentation: README.md
    echo   2. Quick start guide: QUICK_START.md
    echo   3. Deploy to cloud: See DEPLOYMENT.md
    echo.
    pause
    exit /b 0
)
