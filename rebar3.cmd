@echo off
setlocal
set script_dir=%~dp0
escript.exe "%script_dir%rebar3" %*
