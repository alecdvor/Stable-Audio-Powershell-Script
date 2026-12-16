# Must be registered for access to model https://huggingface.co/stabilityai/stable-audio-3-medium

# Confirm not in virtual environment
if ($env:VIRTUAL_ENV -and (Get-Command deactivate -ErrorAction SilentlyContinue)) {
    deactivate *>$null
}
Set-Location C:\

# ==========================================
# Helper Functions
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

function Invoke-Checked {
    param(
        [scriptblock]$Command,
        [string]$ErrorMessage
    )
    & $Command
    if ($LASTEXITCODE -ne 0) {
        Write-Error "[FAIL] $ErrorMessage"
        exit 1
    }
}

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
    Invoke-Checked { winget install --id Git.Git -e --source winget --silent --accept-package-agreements --accept-source-agreements } "Git installation failed."
    $gitWasJustInstalled = $true
    Refresh-SessionPath
} else {
    Write-StepHost "Git is already installed."
}

if ($gitWasJustInstalled) {
    Write-StepHost "Launching Git browser authentication. Complete login in your browser to continue..."
    Invoke-Checked { git credential-manager github login } "Git login failed or was cancelled."
    Write-StepHost "Git authentication succeeded."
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
    Invoke-Checked { winget install --id Python.Python.3.13 -e --source winget --silent --accept-package-agreements --accept-source-agreements --override "/quiet InstallAllUsers=0 PrependPath=1 Include_test=0" } "Python installation failed."
} else {
    Write-StepHost "Python is already installed."
}

# ==========================================
# 3. Check & Install UV
# ==========================================
if (-not (Get-Command "uv" -ErrorAction SilentlyContinue)) {
    Write-StepHost "UV was not found. Installing silently..."
    $installerUrl = "https://astral.sh/uv/install.ps1"
    $env:UV_NO_MODIFY_PATH = "0"
    Invoke-Checked { powershell -ExecutionPolicy Bypass -NoProfile -Command "irm '$installerUrl' | iex" } "UV installation failed."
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

Write-StepHost "Dependencies installed and ready."

# ==========================================
# 5. Git Pull
# ==========================================
$baseDir = "C:\git"
$folder  = "$baseDir\stable-audio-3"
$repoUrl = "https://github.com/Stability-AI/stable-audio-3.git"

New-Item -ItemType Directory -Path $baseDir -Force | Out-Null
Set-Location $baseDir

if (Test-Path -Path $folder -PathType Container) {
    Write-StepHost "Local Stable-Audio-3 GitHub folder found."
    $title         = "Repull from Git"
    $message       = "Do you want to delete the $folder directory and repull from GitHub?"
    $options       = [System.Management.Automation.Host.ChoiceDescription[]]@("&Yes", "&No")
    $defaultChoice = 0 # 0 = Yes, 1 = No

    $result = $Host.UI.PromptForChoice($title, $message, $options, $defaultChoice)

    switch ($result) {
        0 {
            Get-ChildItem -Path $folder -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Attributes = 'Normal' }
            Remove-Item -Path $folder -Recurse -Force

            if (Test-Path -Path $folder) {
                Write-Error "[FAIL] Could not delete $folder. Close any open editors or processes using it."
                exit 1
            }

            Write-StepHost "Directory $folder removed for fresh deployment."
            Write-StepHost "Pulling from stable-audio GitHub..."
            Invoke-Checked { git clone $repoUrl } "Git clone failed."
            Set-Location $folder
            Write-StepHost "Pull was successful."
        }
        1 {
            Write-StepHost "User selected No."
            Set-Location $folder
            Write-StepHost "Proceeding with existing git clone."
        }
    }
} else {
    Write-StepHost "Pulling from stable-audio GitHub..."
    Invoke-Checked { git clone $repoUrl } "Git clone failed."
    Set-Location $folder
    Write-StepHost "Pull was successful."
}

# ==========================================
# 6. Virtual Environment & Dependencies
# ==========================================
if (-not (Test-Path ".\.venv\Scripts\Activate.ps1")) {
    Write-StepHost "Setting up .venv and installing dependencies..."
    Invoke-Checked { uv sync --extra ui --extra lora } "uv sync failed."

    .\.venv\Scripts\Activate.ps1

    Write-StepHost "Installing CUDA 12.8 PyTorch 2.7.1..."
    Invoke-Checked { uv pip install torch==2.7.1 torchvision==0.22.1 torchaudio==2.7.1 --index-url https://download.pytorch.org/whl/cu128 } "CUDA PyTorch install failed."

    Write-StepHost "Installing matching cp310 + torch2.7 FlashAttention wheel..."
    Invoke-Checked { uv pip install --force-reinstall --no-deps https://github.com/mjun0812/flash-attention-prebuild-wheels/releases/download/v0.4.10/flash_attn-2.8.2+cu128torch2.7-cp310-cp310-win_amd64.whl } "FlashAttention install failed."
} else {
    Write-StepHost "Existing .venv found. Activating..."
    .\.venv\Scripts\Activate.ps1
}

# ==========================================
# 7. Hugging Face Authentication
# ==========================================
Write-StepHost "Must be registered for access to model https://huggingface.co/stabilityai/stable-audio-3-medium"
Write-StepHost "Checking if PowerShell has Hugging Face token..."

if (-not $env:HF_TOKEN -and -not (Test-Path "$HOME\.cache\huggingface\token")) {
    Write-StepHost "Hugging Face token not found."
    Write-StepHost "Go to https://huggingface.co/settings/tokens to generate a token for the next prompt."
    Invoke-Checked { hf auth login } "Hugging Face login failed."
}
Write-StepHost "Hugging Face token ready."

# ==========================================
# 8. Launch Browser Watcher & Gradio
# ==========================================
$browserJob = Start-Job -ScriptBlock {
    $deadline = (Get-Date).AddMinutes(3)
    while ((Get-Date) -lt $deadline) {
        try {
            $client = New-Object System.Net.Sockets.TcpClient("127.0.0.1", 7860)
            $client.Close()
            Start-Process "http://127.0.0.1:7860"
            break
        } catch {
            Start-Sleep -Seconds 1
        }
    }
}

try {
    Write-StepHost "Launching Gradio UI..."
    python run_gradio.py --model medium
} finally {
    Stop-Job $browserJob -ErrorAction SilentlyContinue
    Remove-Job $browserJob -ErrorAction SilentlyContinue
}
