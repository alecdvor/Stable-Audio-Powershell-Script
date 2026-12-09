# Python should be installed from official release installer https://www.python.org/downloads/
# Must be registered for access to model https://huggingface.co/stabilityai/stable-audio-open-1.0 

# Confirm not in virtual environment
deactivate 2>$null

# Remove previous build if there
cd C:\
Remove-Item -Path "C:\git\stable-audio-tools" -Recurse -Force -ErrorAction SilentlyContinue

# Fresh clone
cd C:\git
git clone https://github.com/Stability-AI/stable-audio-tools.git
cd C:\git\stable-audio-tools

# Let uv create the default .venv (Python 3.10) and install all repo extras FIRST
uv sync --extra train --extra ui

# Activate .venv
.\.venv\Scripts\Activate.ps1

# Overwrite with CUDA 12.8 PyTorch 2.7.1

uv pip install torch==2.7.1 torchvision==0.22.1 torchaudio==2.7.1 --index-url https://download.pytorch.org/whl/cu128

# Install the matching cp310 + torch2.7 FlashAttention wheel
uv pip install --force-reinstall --no-deps https://github.com/mjun0812/flash-attention-prebuild-wheels/releases/download/v0.4.10/flash_attn-2.8.2+cu128torch2.7-cp310-cp310-win_amd64.whl

uv pip install safetensors huggingface_hub gradio einops matplotlib scipy torchsde pytorch_lightning alias_free_torch einops_exts PyWavelets transformers soundfile

# Wait in the background for port 7860, then open the browser
Start-Job -ScriptBlock {
    while (-not (Test-NetConnection -ComputerName 127.0.0.1 -Port 7860 -InformationLevel Quiet)) {
        Start-Sleep -Seconds 2
    }
    Start-Process "http://127.0.0.1:7860"
} | Out-Null

# Run directly with python 
python3 ./run_gradio.py --pretrained-name stabilityai/stable-audio-open-1.0
