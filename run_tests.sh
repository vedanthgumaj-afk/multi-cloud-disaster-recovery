#!/bin/bash

# Multi-Cloud DR - Automated Local Testing Script for Mac/Linux

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo "============================================================"
echo "Multi-Cloud Disaster Recovery System - Local Test Runner"
echo "============================================================"
echo ""

# Check if Python is installed
if ! command -v python3 &> /dev/null; then
    echo -e "${RED}[ERROR] Python 3 is not installed${NC}"
    echo "Please install Python 3.9+ from https://www.python.org/downloads/"
    exit 1
fi

echo -e "${GREEN}[OK]${NC} Python is installed"
python3 --version
echo ""

# Check if virtual environment exists
if [ ! -d "venv" ]; then
    echo -e "${BLUE}[INFO]${NC} Creating virtual environment..."
    python3 -m venv venv
    echo -e "${GREEN}[OK]${NC} Virtual environment created"
else
    echo -e "${GREEN}[OK]${NC} Virtual environment already exists"
fi
echo ""

# Activate virtual environment
echo -e "${BLUE}[INFO]${NC} Activating virtual environment..."
source venv/bin/activate
echo ""

# Check if requirements.txt exists
if [ ! -f "python/requirements.txt" ]; then
    echo -e "${RED}[ERROR]${NC} python/requirements.txt not found"
    exit 1
fi

# Install dependencies
echo -e "${BLUE}[INFO]${NC} Installing/updating dependencies..."
cd python
pip install -q -r requirements.txt
cd ..
echo -e "${GREEN}[OK]${NC} Dependencies installed"
echo ""

# Check if .env file exists
if [ ! -f "python/.env" ]; then
    echo -e "${BLUE}[INFO]${NC} Creating .env file from template..."
    cp python/.env.example python/.env
    echo -e "${GREEN}[OK]${NC} .env file created"
else
    echo -e "${GREEN}[OK]${NC} .env file exists"
fi
echo ""

# Run tests
echo -e "${BLUE}[INFO]${NC} Running local tests..."
echo ""
python3 test_local.py

if [ $? -eq 0 ]; then
    echo ""
    echo "============================================================"
    echo -e "${GREEN}[SUCCESS] All tests passed!${NC}"
    echo "============================================================"
    echo ""
    echo "The system is ready for deployment."
    echo ""
    echo "Next steps:"
    echo "  1. Review documentation: README.md"
    echo "  2. Quick start guide: QUICK_START.md"
    echo "  3. Deploy to cloud: See DEPLOYMENT.md"
    echo ""
    exit 0
else
    echo ""
    echo "============================================================"
    echo -e "${RED}[FAILED] Some tests failed${NC}"
    echo "============================================================"
    echo ""
    echo "Troubleshooting steps:"
    echo "1. Check that all dependencies installed correctly"
    echo "2. Verify python/.env file exists"
    echo "3. Make sure you're using Python 3.9+"
    echo ""
    exit 1
fi
