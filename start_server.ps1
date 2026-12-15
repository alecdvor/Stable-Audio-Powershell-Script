# Must be registered for access to model https://huggingface.co/stabilityai/stable-audio-3-medium

# Confirm not in virtual environment
if ($env:VIRTUAL_ENV -and (Get-Command deactivate -ErrorAction SilentlyContinue)) {
    deactivate *>$null
}
Set-Location C:\

# ==========================================
# Helper Function: Alternating Write-StepHost
# ==========================================
$script:StepIndex = 0
function Write-StepHost {
    param([string]$Message)

    if ($script:StepIndex % 2 -eq 0) {
        Write-Host $Message -BackgroundColor DarkYellow -ForegroundColor Black
    } else {
        Write-Host $Message -BackgroundColor DarkCyan -ForegroundColor Black
    }
    $script:StepIndex++
}



# ==========================================
# Helper Function: Refresh & Fix Session PATH
# ==========================================
function Refresh-SessionPath {
    $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath    = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $combined    = ($machinePath -split ';') + ($userPath -split ';') | Where-Object { $_ -ne '' } | Select-Object -Unique

    $expectedDirs = @(
        "$env:LOCALAPPDATA\Programs\Python\Python313",
        "$env:LOCALAPPDATA\Programs\Python\Python313\Scripts",
        "$env:ProgramFiles\Python313",
        "$env:ProgramFiles\Python313\Scripts",
        "$env:ProgramFiles\Git\cmd",
        "$env:LOCALAPPDATA\Programs\Git\cmd",
        "$env:USERPROFILE\.local\bin"
    )

    foreach ($dir in $expectedDirs) {
        if ((Test-Path $dir) -and ($combined -notcontains $dir)) {
            $combined = @($dir) + $combined
            
            $currentUserPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
            if ($currentUserPath -notlike "*$dir*") {
                [System.Environment]::SetEnvironmentVariable("Path", "$dir;$currentUserPath", "User")
            }
        }
    }

    $env:Path = $combined -join ';'
    Write-StepHost "Session PATH refreshed."
}

# ==========================================
# 1. Check & Install Git + Browser Login
# ==========================================
$gitWasJustInstalled = $false

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-StepHost "Git not found. Installing via winget..."
    winget install --id Git.Git -e --source winget --silent --accept-package-agreements --accept-source-agreements
    $gitWasJustInstalled = $true
    Refresh-SessionPath
} else {
    Write-StepHost "Git is already installed."
}

if ($gitWasJustInstalled) {
    Write-StepHost "Launching Git browser authentication. Complete login in your browser to continue..."
    git credential-manager github login

    if ($LASTEXITCODE -eq 0) {
        Write-StepHost "Git authentication succeeded."
    } else {
        Write-Error "[FAIL] Git login failed or was cancelled."
        exit 1
    }
}

# ==========================================
# 2. Check & Install Python (Bypassing Store Stub)
# ==========================================
$pythonInstalled = $false
if (Get-Command python -ErrorAction SilentlyContinue) {
    $null = python --version 2>&1
    if ($LASTEXITCODE -eq 0) { $pythonInstalled = $true }
}

if (-not $pythonInstalled) {
    Write-StepHost "Python not found. Installing via winget..."
    winget install --id Python.Python.3.13 -e --source winget --silent --accept-package-agreements --accept-source-agreements --override "/quiet InstallAllUsers=0 PrependPath=1 Include_test=0"
} else {
    Write-StepHost "Python is already installed."
}

# ==========================================
# 3. Check & Install UV
# ==========================================
if (-not (Get-Command "uv" -ErrorAction SilentlyContinue)) {
    Write-StepHost "UV was not found. Installing silently..."
    $installerUrl = "https://astral.sh"
    $env:UV_NO_MODIFY_PATH = "0"
    powershell -ExecutionPolicy Bypass -NoProfile -Command "irm '$installerUrl' | iex"
} else {
    Write-StepHost "UV is already installed."
}

# ==========================================
# 4. Reset Session PATH & Final Verification
# ==========================================
Refresh-SessionPath

Write-StepHost "--- Final Environment Check ---"

if (Get-Command git -ErrorAction SilentlyContinue) {
    Write-StepHost "[OK] $(git --version)"
} else {
    Write-Error "[FAIL] Git could not be verified in PATH."
    exit 1
}

$null = python --version 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-StepHost "[OK] $(python --version)"
} else {
    Write-Error "[FAIL] Python could not be verified in PATH."
    exit 1
}

if (Get-Command uv -ErrorAction SilentlyContinue) {
    Write-StepHost "[OK] $(uv --version)"
} else {
    Write-Error "[FAIL] UV could not be verified in PATH."
    exit 1
}

Write-StepHost "Dependencies installed and ready"

# ==========================================
# 5. Git Pull
# ==========================================
$baseDir = "C:\git"
$folder  = "$baseDir\stable-audio-3"
$repoUrl = "https://github.com/Stability-AI/stable-audio-3.git"

New-Item -ItemType Directory -Path $baseDir -Force | Out-Null
Set-Location $baseDir

if (Test-Path -Path $folder -PathType Container) {
    Write-StepHost "Local Stable-Audio-3 github folder found"
    $title   = "Repull from Git"
    $message = "Do you want to delete the $folder directory and repull from github?"
    $options = [System.Management.Automation.Host.ChoiceDescription[]]@("&Yes", "&No")
    
    # 0 = Yes, 1 = No
    $defaultChoice = 0 
    
    $result = $Host.UI.PromptForChoice($title, $message, $options, $defaultChoice)
    
    switch ($result) {
        0 { 
            Get-ChildItem -Path $folder -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Attributes = 'Normal' }
            Remove-Item -Path $folder -Recurse -Force

            if (Test-Path -Path $folder) {
                Write-Error "[FAIL] Could not delete $folder. Close any open editors or processes using it."
                exit 1
            }

            Write-StepHost "Directory $folder removed for fresh deployment"
            Write-StepHost "Pulling from stable-audio github"
            git clone $repoUrl
            Set-Location $folder
            Write-StepHost "Pull was successful"
        }
        1 { 
            Write-StepHost "User selected No"
            Set-Location $folder
            Write-StepHost "Proceeding with exsisting git clone"
        }
    }
} else {
    Write-StepHost "Pulling from stable-audio github"
    git clone $repoUrl
    Set-Location $folder
    Write-StepHost "Pull was successful"
}

Write-StepHost "Must be registered for access to model https://huggingface.co/stabilityai/stable-audio-3-medium"
Write-StepHost "Checking if powershell has Hugging Face token"
if (-not $env:HF_TOKEN -and -not (Test-Path "$HOME\.cache\huggingface\token")) {
    Write-StepHost "Hugging Face Token not found"
    Write-StepHost "Go to https://huggingface.co/settings/tokens to generate a token for the next prompt"
    hf auth login
}
Write-StepHost "Hugging Face Token found!"

# Let uv create the default .venv (Python 3.10) and install all repo extras FIRST
uv sync --extra ui --extra lora

# Activate .venv
.\.venv\Scripts\Activate.ps1

# Overwrite with CUDA 12.8 PyTorch 2.7.1
uv pip install torch==2.7.1 torchvision==0.22.1 torchaudio==2.7.1 --index-url https://download.pytorch.org/whl/cu128

# Install the matching cp310 + torch2.7 FlashAttention wheel
uv pip install --force-reinstall --no-deps https://github.com/mjun0812/flash-attention-prebuild-wheels/releases/download/v0.4.10/flash_attn-2.8.2+cu128torch2.7-cp310-cp310-win_amd64.whl

# Wait in the background for port 7860, then open the browser
Start-Job -ScriptBlock {
    while (-not (Test-NetConnection -ComputerName 127.0.0.1 -Port 7860 -InformationLevel Quiet)) {
        Start-Sleep -Seconds 2
    }
    Start-Process "http://127.0.0.1:7860"
} | Out-Null

# Run directly with python
python run_gradio.py --model medium
