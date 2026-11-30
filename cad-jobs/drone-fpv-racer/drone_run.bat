@echo off
cd /d C:\Users\jon\mediastack\3d-work\builder-brain
"C:\Users\Jon\.local\bin\claude.exe" -p --permission-mode acceptEdits --allowedTools "Read Edit Write Bash Grep Glob mcp__solidcraft__*" < "C:\Users\jon\mediastack\3d-work\builder-brain\jobs\fpv-drone\drone-prompt.txt" > "C:\Users\jon\mediastack\3d-work\builder-brain\jobs\fpv-drone\claude-run.log" 2> "C:\Users\jon\mediastack\3d-work\builder-brain\jobs\fpv-drone\claude-run.err.log"
