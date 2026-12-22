# Baterias na barra de tarefas para os dispositivos Bluetooth conectados (somente leitura).
# Janela transparente de 32 px por dispositivo, posicionada a esquerda da seta da bandeja.
# Use -Teste para ler uma vez, salvar imagens e sair. -Abrir mostra o painel (atalho do menu Iniciar).
param([switch]$Teste, [string]$PastaTeste, [switch]$Abrir)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

public static class Nativo {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool AllowSetForegroundWindow(int processo);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string classe, string titulo);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr pai, IntPtr depois, string classe, string titulo);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder nome, int max);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr depois, int x, int y, int cx, int cy, uint opcoes);
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int atributo, ref int valor, int tamanho);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr processo);
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint de, uint para, bool ligar);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();

    // Sem um clique do usuario o Windows nao deixa tomar a frente: liga a entrada desta linha
    // a da janela da frente por um instante, e ai a troca e aceita
    public static bool Trazer(IntPtr h) {
        if (SetForegroundWindow(h) && GetForegroundWindow() == h) return true;
        uint outra = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
        uint minha = GetCurrentThreadId();
        if (outra == 0 || outra == minha) return SetForegroundWindow(h);
        AttachThreadInput(minha, outra, true);
        bool ok = SetForegroundWindow(h);
        AttachThreadInput(minha, outra, false);
        return ok;
    }
}

// Janela com transparencia por pixel, que nao rouba o foco e nao aparece no Alt+Tab
public class JanelaBarra : Form {
    [StructLayout(LayoutKind.Sequential)] struct PONTO { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct TAMANHO { public int CX, CY; }
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct MISTURA { public byte Op, Flags, Alfa, Formato; }

    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr obj);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr obj);
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dcTela, IntPtr posicao, ref TAMANHO tamanho, IntPtr dcOrigem, ref PONTO origem, int chave, ref MISTURA mistura, int flags);

    protected override bool ShowWithoutActivation { get { return true; } }

    protected override CreateParams CreateParams {
        get {
            CreateParams p = base.CreateParams;
            // POPUP: sem a largura minima que o Windows impoe a janelas comuns
            p.Style = unchecked((int)0x80000000);
            // LAYERED, TOOLWINDOW, NOACTIVATE, TOPMOST
            p.ExStyle |= 0x00080000 | 0x00000080 | 0x08000000 | 0x00000008;
            return p;
        }
    }

    public bool Desenhar(Bitmap imagem) {
        Size = imagem.Size;
        IntPtr tela = GetDC(IntPtr.Zero);
        IntPtr memoria = CreateCompatibleDC(tela);
        IntPtr bits = imagem.GetHbitmap(Color.FromArgb(0));
        IntPtr antigo = SelectObject(memoria, bits);
        TAMANHO t = new TAMANHO(); t.CX = imagem.Width; t.CY = imagem.Height;
        PONTO origem = new PONTO();
        MISTURA m = new MISTURA(); m.Alfa = 255; m.Formato = 1;
        bool ok = UpdateLayeredWindow(Handle, tela, IntPtr.Zero, ref t, memoria, ref origem, 0, ref m, 2);
        SelectObject(memoria, antigo);
        DeleteObject(bits);
        DeleteDC(memoria);
        ReleaseDC(IntPtr.Zero, tela);
        return ok;
    }
}

// Quando a barra de tarefas ganha o foco (um clique nela ou nas baterias), ela passa por cima
// das baterias. Volta na hora e de novo a cada 15 ms por um instante (a barra as vezes se move
// alguns ms depois do aviso), em vez de esperar o proximo ciclo de 200 ms: e isso que evita a piscada.
public static class VigiaBarra {
    delegate void AoEvento(IntPtr gancho, uint evento, IntPtr h, int objeto, int filho, uint linha, uint tempo);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr modulo, AoEvento proc, uint processo, uint linha, uint opcoes);
    [DllImport("user32.dll")] static extern bool UnhookWinEvent(IntPtr gancho);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr depois, int x, int y, int cx, int cy, uint opcoes);

    static AoEvento proc;   // guardado para o coletor de lixo nao apagar o callback
    static IntPtr gancho = IntPtr.Zero;
    static System.Windows.Forms.Timer repetir;
    static int restantes;
    static IntPtr janela;

    // Com o menu aberto nao disputa a frente com ele (o menu abre colado as baterias)
    public static bool Pausado;

    public static void Iniciar(IntPtr h) {
        janela = h;
        repetir = new System.Windows.Forms.Timer();
        repetir.Interval = 15;
        repetir.Tick += delegate { if (--restantes <= 0) repetir.Stop(); Subir(); };
        proc = delegate { Subir(); restantes = 6; repetir.Stop(); repetir.Start(); };
        // EVENT_SYSTEM_FOREGROUND, fora do processo
        gancho = SetWinEventHook(3, 3, IntPtr.Zero, proc, 0, 0, 0);
    }

    public static void Parar() {
        if (gancho != IntPtr.Zero) UnhookWinEvent(gancho);
        if (repetir != null) repetir.Stop();
    }

    static void Subir() {
        if (Pausado || !IsWindowVisible(janela)) return;
        // TOPMOST, sem mover, sem redimensionar e sem tirar o foco
        SetWindowPos(janela, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010);
    }
}
'@
[void][Nativo]::SetProcessDPIAware()

# Impede abrir duas copias ao mesmo tempo
if (-not $Teste) {
    $novo = $false
    $mutex = New-Object System.Threading.Mutex($true, 'Local\BateriaBandeja', [ref]$novo)
    $script:pedidoAbrir = New-Object System.Threading.EventWaitHandle($false, 'AutoReset', 'Local\BateriaBandeja-Abrir')
    if (-not $novo) {
        # Ja esta aberto: pelo menu Iniciar, pede para a copia aberta mostrar o painel
        if ($Abrir) {
            [void][Nativo]::AllowSetForegroundWindow(-1)
            [void]$script:pedidoAbrir.Set()
        }
        exit
    }
}

$limiteBaixo = 20
$espaco = 32
$script:avisados = @{}
$script:lista = @()
$script:atualizadoEm = $null
$script:painel = $null
$script:painelFechadoEm = [datetime]::MinValue
$script:leitor = $null
$script:dicaAtual = -1

# Desenho de 20 x 10 px medido na bateria de referencia (opacidade de cada pixel)
$contornoModelo = @(
    '0,188,245,255,255,255,255,255,255,255,255,255,255,255,255,255,245,188,0,0',
    '188,199,30,0,0,0,0,0,0,0,0,0,0,0,0,0,30,198,188,0',
    '245,32,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,30,245,0',
    '255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,255,227',
    '255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,255,255',
    '255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,255,255',
    '255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,255,227',
    '245,30,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,28,245,0',
    '188,198,30,0,0,0,0,0,0,0,0,0,0,0,0,0,30,198,188,0',
    '0,188,245,255,255,255,255,255,255,255,255,255,255,255,255,255,245,188,0,0'
) | ForEach-Object { , [int[]]($_ -split ',') }

function Get-Cor([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }

# Fone: o nivel veio do servico Hands-Free. Mouse: pelo nome. O resto e teclado
function Get-Tipo($d) {
    if ($d.Fone) { return 'Fone' }
    if ($d.Nome -match 'Mouse|MX ') { return 'Mouse' }
    return 'Teclado'
}

# Azul = mouse, verde = fone, lilas = teclado, vermelho = bateria baixa
function Get-CorNivel($d) {
    if ($d.Nivel -le $limiteBaixo) { return Get-Cor '#F1908C' }
    switch (Get-Tipo $d) {
        'Mouse' { return Get-Cor '#8CC4F5' }
        'Fone' { return Get-Cor '#9AD9B0' }
        default { return Get-Cor '#C6AEF5' }
    }
}

function Get-Baterias {
    $chaveNivel = '{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2'
    $chaveLigado = '{83DA6326-97A6-4088-9453-A1923F573B29} 15'
    # Fone de ouvido (Bluetooth classico): o nivel fica no servico Hands-Free, da classe System,
    # e nao no aparelho. Guarda por endereco para juntar com o aparelho logo abaixo
    $nivelFone = @{}
    Get-PnpDevice -PresentOnly -Class System -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -match '^BTHENUM\\\{0000111E-' } |
        ForEach-Object {
            $n = (Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName $chaveNivel -ErrorAction SilentlyContinue).Data
            if ($null -ne $n -and $_.InstanceId -match '&([0-9A-F]{12})_C') { $nivelFone[$Matches[1]] = $n }
        }
    Get-PnpDevice -PresentOnly -Class Bluetooth -ErrorAction Stop |
        Where-Object { $_.InstanceId -match '^BTH(LE|ENUM)\\DEV_' } |
        ForEach-Object {
            $p = Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName $chaveNivel, $chaveLigado -ErrorAction SilentlyContinue
            $nivel = ($p | Where-Object KeyName -like '{104EA319*').Data
            $ligado = ($p | Where-Object KeyName -match '83DA6326|IsConnected').Data
            $fone = $false
            if ($null -eq $nivel -and $_.InstanceId -match '^BTHENUM\\DEV_([0-9A-F]{12})') {
                $nivel = $nivelFone[$Matches[1]]
                $fone = $null -ne $nivel
            }
            # Desconectado tambem entra (o painel mostra), desde que ja tenha informado bateria
            if ($null -ne $nivel) {
                [pscustomobject]@{ Id = $_.InstanceId; Nome = "$($_.FriendlyName)".Trim(); Nivel = [int]$nivel; Conectado = [bool]$ligado; Fone = $fone }
            }
        }
}

# Na barra: so os conectados, teclado a esquerda, fone no meio e mouse a direita.
# A virgula impede que uma lista de um item vire o objeto sozinho, sem .Count no PowerShell 5.1
$ordemBarra = @{ Teclado = 0; Fone = 1; Mouse = 2 }
function Get-ItensBarra { , @($script:lista | Where-Object Conectado | Sort-Object { $ordemBarra[(Get-Tipo $_)] }, Nome) }

# Nivel -1 = nenhum dispositivo (contorno cinza, vazio)
function Add-Bateria([System.Drawing.Bitmap]$bmp, [int]$esquerda, [int]$topo, [int]$nivel, $d) {
    $corContorno = [System.Drawing.Color]::White
    if ($nivel -lt 0) { $corContorno = Get-Cor '#8A8A8A' }
    for ($y = 0; $y -lt 10; $y++) {
        for ($x = 0; $x -lt 20; $x++) {
            $op = $contornoModelo[$y][$x]
            if ($op -gt 0) { $bmp.SetPixel($esquerda + $x, $topo + $y, [System.Drawing.Color]::FromArgb($op, $corContorno)) }
        }
    }
    if ($nivel -lt 0) { return }
    $cor = Get-CorNivel $d
    $largura = [int][math]::Max(2, [math]::Min(15, [math]::Round(15.0 * $nivel / 100.0)))
    for ($y = 2; $y -le 7; $y++) {
        for ($x = 2; $x -lt (2 + $largura); $x++) {
            $op = 255
            if (($x -eq 2 -or $x -eq 16) -and ($y -eq 2 -or $y -eq 7)) { $op = 212 }
            $bmp.SetPixel($esquerda + $x, $topo + $y, [System.Drawing.Color]::FromArgb($op, $cor))
        }
    }
}

function New-ImagemBarra {
    $itens = Get-ItensBarra
    $quantos = [math]::Max(1, $itens.Count)
    $bmp = New-Object System.Drawing.Bitmap(($quantos * $espaco), 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    # Opacidade 1: invisivel, mas permite passar o cursor e clicar em toda a area
    $g.Clear([System.Drawing.Color]::FromArgb(1, 0, 0, 0))
    $g.Dispose()
    if ($itens.Count -eq 0) { Add-Bateria $bmp 6 11 -1 $null }
    for ($i = 0; $i -lt $itens.Count; $i++) { Add-Bateria $bmp ($i * $espaco + 6) 11 $itens[$i].Nivel $itens[$i] }
    return $bmp
}

# Posicao logo a esquerda da bandeja, centralizada na altura da barra
function Get-PosicaoBarra([int]$largura) {
    $barra = [Nativo]::FindWindow('Shell_TrayWnd', $null)
    if ($barra -eq [IntPtr]::Zero) { return $null }
    $bandeja = [Nativo]::FindWindowEx($barra, [IntPtr]::Zero, 'TrayNotifyWnd', $null)
    if ($bandeja -eq [IntPtr]::Zero) { return $null }
    $rb = New-Object Nativo+RECT
    $rt = New-Object Nativo+RECT
    [void][Nativo]::GetWindowRect($barra, [ref]$rb)
    [void][Nativo]::GetWindowRect($bandeja, [ref]$rt)
    $y = $rb.Top + [int][math]::Floor(($rb.Bottom - $rb.Top - 32) / 2.0)
    [pscustomobject]@{ X = $rt.Left - $largura - 2; Y = $y; Barra = $barra }
}

# Esconde as baterias quando um programa ocupa a tela inteira
function Test-TelaCheia($barra) {
    $frente = [Nativo]::GetForegroundWindow()
    if ($frente -eq [IntPtr]::Zero) { return $false }
    $classe = New-Object System.Text.StringBuilder 256
    [void][Nativo]::GetClassName($frente, $classe, 256)
    if ($classe.ToString() -match '^(Progman|WorkerW|Shell_TrayWnd|XamlExplorerHostIslandWindow|Windows\.UI\.Core\.CoreWindow)$') { return $false }
    $r = New-Object Nativo+RECT
    [void][Nativo]::GetWindowRect($frente, [ref]$r)
    $tela = [System.Windows.Forms.Screen]::FromHandle($barra).Bounds
    return ($r.Left -le $tela.Left -and $r.Top -le $tela.Top -and $r.Right -ge $tela.Right -and $r.Bottom -ge $tela.Bottom)
}

function Update-Posicao {
    if (-not $script:janela) { return }
    $p = Get-PosicaoBarra $script:largura
    if (-not $p -or -not [Nativo]::IsWindowVisible($p.Barra) -or (Test-TelaCheia $p.Barra)) {
        if ($script:janela.Visible) { $script:janela.Hide() }
        return
    }
    if (-not $script:janela.Visible) { $script:janela.Show() }
    # Com o menu ou o painel abertos, nao disputa a frente com eles
    if ($script:painel -or $script:menu.Visible) { return }
    # Mantem acima da barra, no tamanho exato, sem tirar o foco (NOACTIVATE)
    [void][Nativo]::SetWindowPos($script:janela.Handle, [IntPtr](-1), $p.X, $p.Y, $script:largura, 32, 0x0010)
}

function Update-Janela {
    if (-not $script:janela) { return }
    $bmp = New-ImagemBarra
    $script:largura = $bmp.Width
    $script:desenhoOk = $script:janela.Desenhar($bmp)
    $bmp.Dispose()
    $script:dicaAtual = -1
    Update-Posicao
}

function Get-TextoDica([int]$indice) {
    $itens = Get-ItensBarra
    if ($itens.Count -eq 0) { return 'Nenhum dispositivo conectado com bateria' }
    $d = $itens[[math]::Max(0, [math]::Min($itens.Count - 1, $indice))]
    return "$($d.Nome): $($d.Nivel)%"
}

function Get-TextoAtualizado {
    if ($script:leitor) { return 'Atualizando...' }
    if (-not $script:atualizadoEm) { return 'Sem leitura' }
    $min = [int][math]::Floor(((Get-Date) - $script:atualizadoEm).TotalMinutes)
    if ($min -lt 1) { return 'Atualizado agora' }
    return "Atualizado h$([char]0x00E1) $min min"
}

function Get-AlturaPainel {
    $altura = 44 + 44
    if ($script:lista.Count -eq 0) { return $altura + 48 }
    foreach ($d in $script:lista) {
        $altura += 54
        if ($d.Conectado -and $d.Nivel -le $limiteBaixo) { $altura += 20 }
    }
    return $altura + 6
}

function Write-Painel([System.Drawing.Graphics]$g, [int]$w, [int]$h) {
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'ClearTypeGridFit'
    $g.Clear((Get-Cor '#2B2B2B'))

    $fTitulo = New-Object System.Drawing.Font('Segoe UI Semibold', 13, [System.Drawing.GraphicsUnit]::Pixel)
    $fTexto = New-Object System.Drawing.Font('Segoe UI', 13, [System.Drawing.GraphicsUnit]::Pixel)
    $fMenor = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.GraphicsUnit]::Pixel)
    $fGlifo = New-Object System.Drawing.Font('Segoe Fluent Icons', 18, [System.Drawing.GraphicsUnit]::Pixel)
    $branco = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $cinza = New-Object System.Drawing.SolidBrush((Get-Cor '#A8A8A8'))
    $trilho = New-Object System.Drawing.SolidBrush((Get-Cor '#454545'))
    $rodape = New-Object System.Drawing.SolidBrush((Get-Cor '#242424'))
    $linha = New-Object System.Drawing.Pen((Get-Cor '#454545'))
    $direita = New-Object System.Drawing.StringFormat
    $direita.Alignment = 'Far'

    $g.DrawString('Bateria', $fTitulo, $branco, 14, 12)
    $g.DrawLine($linha, 0, 40, $w, 40)

    $y = 52
    if ($script:lista.Count -eq 0) {
        $aviso = 'Nenhum dispositivo com bateria'
        if (-not $script:atualizadoEm) { $aviso = 'Lendo os dispositivos...' }
        $g.DrawString($aviso, $fMenor, $cinza, 14, $y + 6)
    }
    foreach ($d in $script:lista) {
        $cor = New-Object System.Drawing.SolidBrush((Get-CorNivel $d))
        $glifo = [string][char]0xE765
        switch (Get-Tipo $d) {
            'Mouse' { $glifo = [string][char]0xE962 }
            'Fone' { $glifo = [string][char]0xE7F6 }
        }
        $larguraTrilho = $w - 62
        $g.FillRectangle($trilho, 49, $y + 28, $larguraTrilho, 4)
        if (-not $d.Conectado) {
            # Pareado, mas desligado ou fora de alcance: o ultimo nivel guardado pode estar velho
            $g.DrawString($glifo, $fGlifo, $cinza, 12, $y)
            $g.DrawString($d.Nome, $fTexto, $cinza, 46, $y)
            $g.DrawString('Desconectado', $fMenor, $cinza, (New-Object System.Drawing.RectangleF(46, ($y + 1), ($w - 60), 20)), $direita)
            $y += 54
            $cor.Dispose()
            continue
        }
        $g.DrawString($glifo, $fGlifo, $branco, 12, $y)
        $g.DrawString($d.Nome, $fTexto, $branco, 46, $y)
        $corTexto = $branco
        if ($d.Nivel -le $limiteBaixo) { $corTexto = $cor }
        $g.DrawString("$($d.Nivel)%", $fTitulo, $corTexto, (New-Object System.Drawing.RectangleF(46, $y, ($w - 60), 20)), $direita)
        $g.FillRectangle($cor, 49, $y + 28, [int]($larguraTrilho * [math]::Min(100, $d.Nivel) / 100), 4)
        $y += 54
        if ($d.Nivel -le $limiteBaixo) {
            $g.DrawString('Bateria baixa', $fMenor, $cinza, 46, $y - 16)
            $y += 20
        }
        $cor.Dispose()
    }

    $g.FillRectangle($rodape, 0, $h - 40, $w, 40)
    $g.DrawLine($linha, 0, $h - 40, $w, $h - 40)
    $g.DrawString((Get-TextoAtualizado), $fMenor, $cinza, 14, $h - 29)
    $g.DrawString([string][char]0xE72C, $fGlifo, $branco, $w - 38, $h - 29)

    foreach ($o in $fTitulo, $fTexto, $fMenor, $fGlifo, $branco, $cinza, $trilho, $rodape, $linha, $direita) { $o.Dispose() }
}

function Set-PosicaoPainel([bool]$pertoDaBarra) {
    $form = $script:painel
    $form.Height = Get-AlturaPainel
    $cursor = [System.Windows.Forms.Cursor]::Position
    # Aberto pelo menu Iniciar o cursor pode estar em qualquer lugar: ancora nas baterias
    $p = Get-PosicaoBarra $script:largura
    if ($pertoDaBarra -and $p) { $cursor = New-Object System.Drawing.Point(($p.X + [int]($script:largura / 2)), ($p.Y + 16)) }
    $tela = [System.Windows.Forms.Screen]::FromPoint($cursor)
    $area = $tela.WorkingArea
    $x = [math]::Max($area.Left + 8, [math]::Min($cursor.X - [int]($form.Width / 2), $area.Right - $form.Width - 8))
    # Funciona com a barra de tarefas no topo ou embaixo
    if ($cursor.Y -lt ($tela.Bounds.Top + $tela.Bounds.Height / 2)) { $y = $area.Top + 8 }
    else { $y = $area.Bottom - $form.Height - 8 }
    $form.Location = New-Object System.Drawing.Point($x, $y)
}

function Show-Painel([switch]$PertoDaBarra) {
    if ($PertoDaBarra) {
        if ($script:painel) { [void][Nativo]::Trazer($script:painel.Handle); return }
    } else {
        # Clicar na bateria com o painel aberto apenas fecha o painel
        if (((Get-Date) - $script:painelFechadoEm).TotalMilliseconds -lt 400) { return }
        if ($script:painel) { $script:painel.Close(); return }
    }

    $form = New-Object System.Windows.Forms.Form
    $form.FormBorderStyle = 'None'
    $form.StartPosition = 'Manual'
    $form.ShowInTaskbar = $false
    $form.TopMost = $true
    $form.Width = 300
    $form.KeyPreview = $true
    $form.Add_Paint({ param($origem, $e) Write-Painel $e.Graphics $origem.ClientSize.Width $origem.ClientSize.Height })
    $form.Add_Deactivate({ param($origem) $origem.Close() })
    $form.Add_KeyDown({ param($origem, $e) if ($e.KeyCode -eq 'Escape') { $origem.Close() } })
    $form.Add_FormClosed({ $script:painel = $null; $script:painelFechadoEm = Get-Date })
    $form.Add_MouseClick({
        param($origem, $e)
        if ($e.Y -ge ($origem.ClientSize.Height - 40) -and $e.X -ge ($origem.ClientSize.Width - 48)) { Start-Leitura }
    })
    $script:painel = $form
    Set-PosicaoPainel $PertoDaBarra
    $arredondado = 2
    [void][Nativo]::DwmSetWindowAttribute($form.Handle, 33, [ref]$arredondado, 4)
    $form.Show()
    if ($PertoDaBarra) { [void][Nativo]::Trazer($form.Handle) }
    else { [void][Nativo]::SetForegroundWindow($form.Handle) }
}

# O aviso do Windows precisa de um icone na bandeja: ele aparece so durante o aviso
function Show-Aviso([string]$titulo, [string]$texto) {
    $script:iconeAviso.Visible = $true
    $script:iconeAviso.ShowBalloonTip(8000, $titulo, $texto, 'Warning')
    $script:fimAviso.Stop()
    $script:fimAviso.Start()
}

# A leitura leva alguns segundos, por isso roda em segundo plano
function Start-Leitura {
    if ($script:leitor) { return }
    $script:leitor = [powershell]::Create()
    [void]$script:leitor.AddScript(${function:Get-Baterias}.ToString())
    $script:tarefa = $script:leitor.BeginInvoke()
    $script:espera.Start()
    if ($script:painel) { $script:painel.Invalidate() }
}

function Complete-Leitura {
    if (-not $script:leitor -or -not $script:tarefa.IsCompleted) { return }
    $script:espera.Stop()
    $resultado = $null
    $falhou = $false
    try { $resultado = @($script:leitor.EndInvoke($script:tarefa)) }
    catch { $falhou = $true }  # falha de leitura: mantem o ultimo valor
    $script:leitor.Dispose()
    $script:leitor = $null
    if (-not $falhou) { Update-Dados $resultado }
    elseif ($script:painel) { $script:painel.Invalidate() }
}

function Update-Dados($leitura) {
    # O mesmo aparelho pode ter mais de um registro (pareado de novo, por exemplo):
    # os conectados valem por todos; se nenhum estiver conectado, mostra um so
    $unicos = foreach ($grupo in @($leitura | Group-Object Nome)) {
        $ligados = @($grupo.Group | Where-Object Conectado)
        if ($ligados.Count -gt 0) { $ligados } else { $grupo.Group[0] }
    }
    # Conectados primeiro; depois mouse, teclado e fone
    $ordemPainel = @{ Mouse = 0; Teclado = 1; Fone = 2 }
    $script:lista = @($unicos | Sort-Object { -not $_.Conectado }, { $ordemPainel[(Get-Tipo $_)] }, Nome)
    $script:atualizadoEm = Get-Date

    $novos = @()
    foreach ($d in $script:lista) {
        if (-not $d.Conectado) { continue }
        if ($d.Nivel -le $limiteBaixo -and -not $script:avisados[$d.Id]) {
            $novos += $d
            $script:avisados[$d.Id] = $true
        }
        # So volta a avisar depois de recarregar
        if ($d.Nivel -gt ($limiteBaixo + 5)) { $script:avisados[$d.Id] = $false }
    }

    Update-Janela

    if ($novos.Count -gt 0 -and -not $Teste) {
        $titulo = 'Bateria baixa'
        $texto = ($novos | ForEach-Object { "$($_.Nome) est$([char]0x00E1) com $($_.Nivel)%." }) -join ' '
        Show-Aviso $titulo "$texto Coloque para carregar."
    }
    if ($script:painel) {
        $script:painel.Height = Get-AlturaPainel
        $script:painel.Invalidate()
    }
}

$script:janela = New-Object JanelaBarra
$script:largura = $espaco
$script:janela.FormBorderStyle = 'None'
$script:janela.ControlBox = $false
$script:janela.AutoScaleMode = 'None'
$script:janela.StartPosition = 'Manual'
$script:janela.ShowInTaskbar = $false
$script:janela.Location = New-Object System.Drawing.Point(-2000, -2000)

$script:menu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$script:menu.Items.Add('Atualizar agora', $null, { Start-Leitura })
[void]$script:menu.Items.Add('Sair', $null, { [System.Windows.Forms.Application]::Exit() })
$script:menu.Add_Opened({ [VigiaBarra]::Pausado = $true })
$script:menu.Add_Closed({ [VigiaBarra]::Pausado = $false })

$script:dica = New-Object System.Windows.Forms.ToolTip
$script:dica.ShowAlways = $true
$script:dica.InitialDelay = 300
$script:janela.Add_MouseMove({
    param($origem, $e)
    $indice = [int][math]::Floor($e.X / $espaco)
    if ($indice -ne $script:dicaAtual) {
        $script:dicaAtual = $indice
        $script:dica.SetToolTip($origem, (Get-TextoDica $indice))
    }
})
$script:janela.Add_MouseUp({
    param($origem, $e)
    if ($e.Button -eq 'Left') { Show-Painel }
    elseif ($e.Button -eq 'Right') {
        [void][Nativo]::SetForegroundWindow($origem.Handle)
        $script:menu.Show([System.Windows.Forms.Cursor]::Position)
    }
})

$script:iconeAviso = New-Object System.Windows.Forms.NotifyIcon
$script:iconeAviso.Icon = [System.Drawing.SystemIcons]::Warning
$script:iconeAviso.Text = 'Bateria baixa'
$script:fimAviso = New-Object System.Windows.Forms.Timer
$script:fimAviso.Interval = 12000
$script:fimAviso.Add_Tick({ $script:fimAviso.Stop(); $script:iconeAviso.Visible = $false })

$script:espera = New-Object System.Windows.Forms.Timer
$script:espera.Interval = 500
$script:espera.Add_Tick({ Complete-Leitura })

if ($Teste) {
    Start-Leitura
    while ($script:leitor) { Start-Sleep -Milliseconds 200; Complete-Leitura }
    $imagem = New-ImagemBarra
    $p = Get-PosicaoBarra $imagem.Width
    "Desenho aceito pelo Windows: $($script:desenhoOk)"
    "Posicao calculada: x=$($p.X) y=$($p.Y) largura=$($imagem.Width)"
    'Barra:'
    for ($i = 0; $i -lt (Get-ItensBarra).Count; $i++) { '  ' + (Get-TextoDica $i) }
    'Painel:'
    foreach ($d in $script:lista) {
        if ($d.Conectado) { "  $($d.Nome): $($d.Nivel)%" } else { "  $($d.Nome): desconectado" }
    }
    if ($PastaTeste) {
        # Painel no tamanho real
        $alturaPainel = Get-AlturaPainel
        $quadro = New-Object System.Drawing.Bitmap(300, $alturaPainel)
        $g = [System.Drawing.Graphics]::FromImage($quadro)
        Write-Painel $g 300 $alturaPainel
        $quadro.Save((Join-Path $PastaTeste 'teste-painel.png'))
        $g.Dispose(); $quadro.Dispose()
        # Baterias sobre a cor da barra, ampliadas 8x
        $folha = New-Object System.Drawing.Bitmap(($imagem.Width * 8), 256)
        $g = [System.Drawing.Graphics]::FromImage($folha)
        $g.Clear((Get-Cor '#222221'))
        $g.InterpolationMode = 'NearestNeighbor'; $g.PixelOffsetMode = 'Half'
        $g.DrawImage($imagem, 0, 0, $imagem.Width * 8, 256)
        $folha.Save((Join-Path $PastaTeste 'teste-barra.png'))
        $g.Dispose(); $folha.Dispose()
    }
    $imagem.Dispose()
    $script:janela.Dispose()
    exit
}

$posicao = New-Object System.Windows.Forms.Timer
$posicao.Interval = 200
$posicao.Add_Tick({
    if ($script:pedidoAbrir.WaitOne(0)) { Show-Painel -PertoDaBarra }
    Update-Posicao
})

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 120000   # atualiza a cada 2 minutos
$timer.Add_Tick({ Start-Leitura })

$script:janela.Show()
Update-Janela
[VigiaBarra]::Iniciar($script:janela.Handle)
$posicao.Start()
$timer.Start()
Start-Leitura
if ($Abrir) { Show-Painel -PertoDaBarra }

[System.Windows.Forms.Application]::Run()

$timer.Stop(); $posicao.Stop()
[VigiaBarra]::Parar()
$script:iconeAviso.Visible = $false
$script:iconeAviso.Dispose()
$script:janela.Dispose()
$mutex.ReleaseMutex()
