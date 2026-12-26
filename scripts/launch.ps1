# ============================================================
# 用法: pwsh -NoProfile -File .git/goal-driven/<task>/launch.ps1 <round> <worker args...>
# INPUT : logs/round-<round>-prompt.md；<worker args> 为所选 Worker 命令（不含提示词）
# OUTPUT: logs/round-<round>-worker.{pid,log,exit}；立即返回
# POS   : Goal-Driven Master 的 Worker 后台启动器（Windows, PowerShell 7）
# ============================================================
$N, $cmd = $args
$f = "$PSScriptRoot\logs\round-$N-worker"; $p = "$PSScriptRoot\logs\round-$N-prompt.md"
# Windows 命令行上限为 32767 字符
if ((Get-Content -Raw $p).Length -gt 30000) { throw "prompt exceeds 30000 characters: $p" }
$q = ($cmd | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ' '
# Worker 输出按 UTF-8 解码；无法启动时（如命令不存在）错误写入日志，退出码为 1
$w = "[Console]::OutputEncoding = [Text.Encoding]::UTF8; `$c = 1`n" +
  "try { & $q (Get-Content -Raw '$p') *> '$f.log'; `$c = `$LASTEXITCODE } catch { `"`$_`" >> '$f.log' }`n" +
  "`$c > '$f.exit.tmp'; Move-Item '$f.exit.tmp' '$f.exit'"
$proc = Start-Process pwsh -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -NonInteractive -EncodedCommand $([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($w)))"
$proc.Id > "$f.pid"
