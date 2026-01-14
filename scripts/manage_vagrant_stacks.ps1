<#
PowerShell script pour gérer des stacks Vagrant sous Windows.
Fonctions principales : Get-VagrantStacks, Show-Menu, Start-Stack, Manage-ExistingStack

Usage : lancer ce script depuis PowerShell (PowerShell 5+)
Exemple : .\manage_vagrant_stacks.ps1 -RootPath C:\mes-stacks

Ce script :
- scanne récursivement un dossier racine à la recherche de Vagrantfile
- affiche un menu interactif pour sélectionner une stack
- gère l'état existant (running, poweroff, not_created) et propose des actions
- lance `vagrant up --provision` lorsque demandé

#>

param(
    [string]$RootPath = "."
)

function Check-VagrantInstalled {
    # Vérifie que la commande vagrant est disponible
    $vagrantCmd = Get-Command vagrant -ErrorAction SilentlyContinue
    if (-not $vagrantCmd) {
        Write-Host "Erreur : Vagrant n'est pas installé ou n'est pas dans le PATH." -ForegroundColor Red
        Write-Host "Installez Vagrant ou ajoutez-le au PATH, puis relancez ce script." -ForegroundColor Yellow
        return $false
    }
    return $true
}

function Get-VagrantStacks {
    param(
        [string]$Path = "."
    )
    # Renvoie une liste d'objets PSCustomObject avec Name et Path pour chaque dossier contenant un Vagrantfile
    try {
        $root = Resolve-Path -Path $Path -ErrorAction Stop
    } catch {
        Write-Host "Chemin racine introuvable : $Path" -ForegroundColor Red
        return @()
    }

    Write-Host "Scan récursif de : $($root.Path) ..." -ForegroundColor Cyan

    try {
        $files = Get-ChildItem -Path $root.Path -Recurse -Force -Filter Vagrantfile -ErrorAction SilentlyContinue
    } catch {
        Write-Host "Erreur lors du scan du dossier : $($_.Exception.Message)" -ForegroundColor Red
        return @()
    }

    if (-not $files) { return @() }

    $groups = $files | Group-Object DirectoryName
    $stacks = foreach ($g in $groups) {
        [PSCustomObject]@{
            Name = Split-Path $g.Name -Leaf
            Path = $g.Name
        }
    }
    return $stacks
}

function Show-Menu {
    param(
        [Parameter(Mandatory=$true)]
        [array]$Stacks
    )
    # Affiche le menu et retourne l'index choisi (0-based), 'R' pour rescanner, 'Q' pour quitter
    while ($true) {
        Clear-Host
        Write-Host "Stacks Vagrant détectées :" -ForegroundColor Green
        for ($i = 0; $i -lt $Stacks.Count; $i++) {
            $item = $Stacks[$i]
            Write-Host "[$($i+1)] $($item.Name)    -    $($item.Path)"
        }
        Write-Host "`n[R] Rescanner`t[Q] Quitter" -ForegroundColor DarkCyan
        $choice = Read-Host "Entrez le numéro de la stack à lancer, R ou Q"

        if ($choice -match '^[Rr]$') { return 'R' }
        if ($choice -match '^[Qq]$') { return 'Q' }
        if ($choice -match '^[0-9]+$') {
            $num = [int]$choice
            if ($num -ge 1 -and $num -le $Stacks.Count) {
                return $num - 1
            }
        }
        Write-Host "Choix invalide, veuillez réessayer." -ForegroundColor Yellow
        Start-Sleep -Seconds 1
    }
}

function Run-Vagrant {
    param(
        [Parameter(Mandatory=$true)]
        [string[]]$Args
    )
    # Exécute la commande vagrant avec les arguments fournis et affiche la sortie
    try {
        & vagrant @Args
        $exit = $LASTEXITCODE
        if ($exit -ne 0) {
            Write-Host "La commande 'vagrant $($Args -join ' ')'' a retourné un code $exit" -ForegroundColor Yellow
        }
        return $exit
    } catch {
        Write-Host "Erreur d'exécution de Vagrant : $($_.Exception.Message)" -ForegroundColor Red
        return 1
    }
}

function Manage-ExistingStack {
    param(
        [Parameter(Mandatory=$true)]
        [string]$StackPath
    )
    # Analyse l'état de la stack via `vagrant status --machine-readable`
    # Propose des actions selon l'état et exécute celles choisies.
    Write-Host "Vérification du statut Vagrant dans : $StackPath" -ForegroundColor Cyan

    try {
        $statusRaw = & vagrant status --machine-readable 2>&1
    } catch {
        Write-Host "Impossible d'exécuter 'vagrant status' : $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }

    if (-not $statusRaw) {
        Write-Host "Aucune sortie de 'vagrant status' — la stack pourrait être non créée." -ForegroundColor Yellow
        $states = @('not_created')
    } else {
        $lines = $statusRaw -split "`n"
        $states = @()
        foreach ($line in $lines) {
            $cols = $line -split ','
            if ($cols.Count -ge 4) {
                $type = $cols[2].Trim()
                $data = $cols[3].Trim()
                if ($type -eq 'state') { $states += $data }
            }
        }
        if (-not $states) { $states = @('unknown') }
    }

    $statesUnique = $states | Sort-Object -Unique
    Write-Host "États détectés : $($statesUnique -join ', ')" -ForegroundColor Gray

    # Si une machine est en running, proposer halt/destroy/none
    if ($statesUnique -contains 'running') {
        Write-Host "Une ou plusieurs machines sont en 'running'." -ForegroundColor Green
        Write-Host "[1] Arrêter la stack (vagrant halt)"
        Write-Host "[2] Détruire la stack (vagrant destroy -f)"
        Write-Host "[3] Ne rien faire"
        $sel = Read-Host "Choix (1/2/3)"
        switch ($sel) {
            '1' { Run-Vagrant -Args @('halt') ; return $true }
            '2' { Run-Vagrant -Args @('destroy','-f') ; return $true }
            default { return $false }
        }
    }

    # Si machines arrêtées/poweroff/not_created => proposer up/destroy/none
    if ($statesUnique -contains 'poweroff' -or $statesUnique -contains 'stopped' -or $statesUnique -contains 'not_created' -or $statesUnique -contains 'suspended') {
        Write-Host "Machines détectées en état stoppé / non-créé / suspended." -ForegroundColor Yellow
        Write-Host "[1] Relancer la stack (vagrant up --provision)"
        Write-Host "[2] Détruire la stack (vagrant destroy -f)"
        Write-Host "[3] Ne rien faire"
        $sel = Read-Host "Choix (1/2/3)"
        switch ($sel) {
            '1' { Run-Vagrant -Args @('up','--provision') ; return $true }
            '2' { Run-Vagrant -Args @('destroy','-f') ; return $true }
            default { return $false }
        }
    }

    Write-Host "État(s) non gérés automatiquement : $($statesUnique -join ', ')" -ForegroundColor Yellow
    Write-Host "Aucune action automatique effectuée." -ForegroundColor Gray
    return $false
}

function Start-Stack {
    param(
        [Parameter(Mandatory=$true)]
        [string]$StackPath
    )
    # Se place dans le dossier de la stack et lance la procédure adaptée
    if (-not (Test-Path -Path $StackPath)) {
        Write-Host "Le chemin de la stack n'existe pas : $StackPath" -ForegroundColor Red
        return
    }

    Push-Location -Path $StackPath
    try {
        # Vérifier d'abord si un Vagrantfile est présent
        if (-not (Test-Path -Path (Join-Path -Path $StackPath -ChildPath 'Vagrantfile'))) {
            Write-Host "Aucun Vagrantfile trouvé dans $StackPath" -ForegroundColor Red
            return
        }

        # Interroger l'état et proposer des actions
        $actionDone = Manage-ExistingStack -StackPath $StackPath

        if (-not $actionDone) {
            # Si aucune action précédente n'a été effectuée, proposer de lancer la stack
            $resp = Read-Host "Voulez-vous lancer la stack maintenant avec 'vagrant up --provision' ? (O/N)"
            if ($resp -match '^[Oo]') {
                Run-Vagrant -Args @('up','--provision')
            } else {
                Write-Host "Aucune action effectuée sur la stack." -ForegroundColor Gray
            }
        }

    } finally {
        Pop-Location
    }
}

# ----- Main -----
if (-not (Check-VagrantInstalled)) { exit 1 }

while ($true) {
    $stacks = Get-VagrantStacks -Path $RootPath
    if (-not $stacks -or $stacks.Count -eq 0) {
        Write-Host "Aucun Vagrantfile trouvé sous : $RootPath" -ForegroundColor Yellow
        $resp = Read-Host "Voulez-vous rescanner un autre chemin ? Entrez le chemin, ou Q pour quitter"
        if ($resp -match '^[Qq]') { break }
        if ($resp) { $RootPath = $resp ; continue }
        break
    }

    $choice = Show-Menu -Stacks $stacks
    if ($choice -eq 'Q') { break }
    if ($choice -eq 'R') { continue }
    if ($choice -is [int]) {
        $stack = $stacks[$choice]
        Write-Host "Vous avez sélectionné : $($stack.Name) -> $($stack.Path)" -ForegroundColor Green
        Start-Stack -StackPath $stack.Path

        $again = Read-Host "Voulez-vous gérer/autre stack ? (O/N)"
        if ($again -notmatch '^[Oo]') { break }
        # sinon, on affiche de nouveau le menu (boucle continue)
    } else {
        Write-Host "Retour inattendu du menu : $choice" -ForegroundColor Yellow
        break
    }
}

Write-Host "Fin du script. Merci." -ForegroundColor Cyan
