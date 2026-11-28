@echo off
setlocal
cd /d "%~dp0"
where codex >nul 2>&1
if errorlevel 1 (
  echo Codex CLI nao encontrado. Instale e autentique o Codex CLI antes de executar.
  pause
  exit /b 1
)
if not exist "RUN_PROJECT.md" (
  echo RUN_PROJECT.md nao encontrado. Extraia o pacote completo na raiz do repositorio.
  pause
  exit /b 1
)
call codex exec --sandbox workspace-write - < "RUN_PROJECT.md"
set "RC=%ERRORLEVEL%"
echo.
echo Codex terminou com codigo %RC%. Consulte PROGRESS.md e o resultado acima.
echo Se necessario, execute este arquivo novamente para retomar.
pause
exit /b %RC%
