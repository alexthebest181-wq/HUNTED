# Runs the server rule tests on a throwaway local Postgres: .\run.ps1 -Port 54329
param([int]$Port=54329,[string]$PgHost='127.0.0.1')
$here=$PSScriptRoot; $mig=Join-Path (Split-Path $here) 'migrations'
$conn=@('-h',$PgHost,'-p',$Port,'-U','postgres','-X','-q','-v','ON_ERROR_STOP=1')
$env:PGOPTIONS='-c client_min_messages=notice'
# One template database, then one copy per suite so suites can run at the same time.
& psql @conn -d postgres -c 'drop database if exists hunted_tpl' -c 'create database hunted_tpl' 2>$null
$files=@((Join-Path $here '00_shim.sql'))+(Get-ChildItem $mig -Filter *.sql | Sort-Object Name | ForEach-Object FullName)+@((Join-Path $here '01_helpers.sql'))
foreach($f in $files){
  $sql=[IO.File]::ReadAllText($f) -replace '(?s)create extension if not exists pg_cron;.*$',''   # pg_cron exists only on Supabase
  $tmp=[IO.Path]::GetTempFileName(); [IO.File]::WriteAllText($tmp,$sql)
  & psql @conn -d hunted_tpl -f $tmp; $code=$LASTEXITCODE; Remove-Item $tmp
  if($code -ne 0){ Write-Output "MIGRATION FAILED: $f"; exit 1 }
}
$jobs=foreach($s in Get-ChildItem $here -Filter 'test_*.sql'){
  $db='hunted_'+$s.BaseName
  & psql @conn -d postgres -c "drop database if exists $db" -c "create database $db template hunted_tpl" 2>$null
  $log=[IO.Path]::GetTempFileName()
  $p=Start-Process psql -ArgumentList (($conn+@('-d',$db,'-f',"`"$($s.FullName)`"")) -join ' ') -NoNewWindow -PassThru -RedirectStandardOutput "$log.out" -RedirectStandardError $log
  $null=$p.Handle; @{n=$s.BaseName;p=$p;log=$log}
}
$bad=0
foreach($j in $jobs){
  $j.p.WaitForExit(); $t=Get-Content $j.log
  $ok=@($t | Select-String 'ok - ').Count
  if($j.p.ExitCode -eq 0){ "PASS $($j.n): $ok checks" } else { $bad++; "FAIL $($j.n) after $ok checks"; $t | Select-String 'ERROR|CONTEXT|FAILED' | Select-Object -First 6 }
}
exit $bad
