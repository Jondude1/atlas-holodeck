$job = 'C:\Users\jon\mediastack\3d-work\builder-brain\jobs\fpv-drone'
$args = @('-p', '--permission-mode', 'acceptEdits', '--allowedTools', 'Read Edit Write Bash Grep Glob mcp__solidcraft__*')
$p = Start-Process -FilePath 'C:\Users\Jon\.local\bin\claude.exe' -ArgumentList $args -WorkingDirectory 'C:\Users\jon\mediastack\3d-work\builder-brain' -RedirectStandardInput "$job\drone-prompt.txt" -RedirectStandardOutput "$job\claude-run.log" -RedirectStandardError "$job\claude-run.err.log" -NoNewWindow -PassThru
$p.Id
