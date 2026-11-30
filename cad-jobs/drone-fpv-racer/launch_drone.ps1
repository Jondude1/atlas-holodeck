$job = 'C:\Users\jon\mediastack\3d-work\builder-brain\jobs\fpv-drone'
$prompt = 'Read the brief at C:\Users\jon\mediastack\3d-work\builder-brain\jobs\fpv-drone\BRIEF.md and execute it fully per BUILDER.md. Write all deliverables into jobs\fpv-drone and append the FEEDBACK entry. Report a summary when done.'
$args = '-p "' + $prompt + '" --permission-mode acceptEdits --allowedTools "Read Edit Write Bash Grep Glob"'
$p = Start-Process -FilePath 'C:\Users\Jon\.local\bin\claude.exe' -ArgumentList $args -WorkingDirectory 'C:\Users\jon\mediastack\3d-work\builder-brain' -RedirectStandardOutput "$job\claude-run.log" -RedirectStandardError "$job\claude-run.err.log" -NoNewWindow -PassThru
$p.Id
