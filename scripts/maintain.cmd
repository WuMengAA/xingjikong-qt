@echo off
rem Stelarith repo doctor (read-only). Example: maintain.cmd --gates --duplicates
node "%~dp0maintain.mjs" %*
