# Lee los precios de las tiendas, guarda datos/datos.json y manda los avisos por ntfy.
# Funciona en Windows PowerShell 5.1 y en PowerShell 7 (GitHub Actions).
# Este archivo se mantiene sin acentos a proposito, para que 5.1 lo lea bien.
param([string]$Carpeta = $PSScriptRoot, [switch]$SinRed)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$UA = 'PreciosTCG/1.0 (uso personal)'
$Inv = [Globalization.CultureInfo]::InvariantCulture
$Utf8 = New-Object Text.UTF8Encoding($false)
$Ahora = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

function Read-Json($ruta) {
    if (-not (Test-Path $ruta)) { return $null }
    $r = [IO.File]::ReadAllText($ruta, $Utf8) | ConvertFrom-Json
    return $r
}
function Get-Json($url, $sesion) {
    for ($i = 1; ; $i++) {
        try {
            $x = Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 40 -UserAgent $UA -WebSession $sesion
            break
        } catch {
            if ($i -ge 3) { throw }
            Start-Sleep -Seconds (5 * $i)
        }
    }
    Start-Sleep -Milliseconds 700
    $r = $Utf8.GetString($x.RawContentStream.ToArray()) | ConvertFrom-Json
    return $r
}
function Get-Normal([string]$s) {
    $sb = New-Object Text.StringBuilder
    foreach ($c in $s.Normalize([Text.NormalizationForm]::FormD).ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne 'NonSpacingMark') { [void]$sb.Append($c) }
    }
    return $sb.ToString().ToLowerInvariant()
}
function Get-Idioma([string]$variante, [string]$titulo, [string]$defecto) {
    foreach ($t in $variante, $titulo) {
        if ($t -match 'japon|japan|\bjp\b') { return 'japones' }
        if ($t -match 'corean|korean|\((krn?|kor)\)') { return 'coreano' }
        if ($t -match '\bchin[oa]\b|chinese|\((cn|chn)\)') { return 'chino' }
        if ($t -match 'espanol|castellano|spanish|\((es|esp)\)') { return 'espanol' }
        if ($t -match '\bingles|english|\((en|eng|ing)\)') { return 'ingles' }
    }
    return $defecto
}
# Devuelve el tipo de producto, o '' si no es producto sellado.
function Get-Tipo([string]$t, [string]$clase, [string]$idioma) {
    if ($clase -match 'single|slab') { return '' }
    $t = $t -replace '^pokemon( tcg| tgc)?\W+', ''
    if ($t -match '\b[a-z]*\d{1,3}/[a-z]*\d{2,3}\b|\b\d{3} (ar|sr|sar|chr|ur|rr|ma|mur)\b|\([a-z0-9.-]+ [a-z]*\d{1,3}\)') { return '' }
    if ($t -match '\bpsa\b|\bcgc\b|\bbgs\b|gradead|mystery|misterios|blind box|vibes tcg|one piece|lorcana|the gathering|yu-?gi|riftbound|dragon ball|digimon|gundam|star wars|topps|panini') { return '' }
    if ($t -match '\betb\b|elite trainer|entrenador (de )?elite|elite (de )?entrenador|elite box') { return 'etb' }
    if ($t -match 'sleeve gift|^sleeves|^fundas|^protector|acrilic|playmat|tapete|deck box|deckbox|card frame|card holder|^album|^archivador|peluche|plush|funko|^figura|llavero|puzzle|badge|coin set|\bcoin\b|moneda|file (set|collection)') { return '' }
    if ($t -match 'bl[i]ster') { return 'blister' }
    if ($t -match 'bundle' -and $t -notmatch 'deck bundle') { return 'bundle' }
    if ($t -match 'booster box|booster display|display box') { return 'caja' }
    if ($t -notmatch '^(sobre|pack)' -and $t -match '(\d+) (sobres|boosters)' -and [int]$Matches[1] -ge 10) { return 'caja' }
    if ($idioma -in 'japones', 'coreano', 'chino' -and $t -match '^caja' -and
        $t -notmatch 'colec|collect|special|set\b|gift|premium|figur|deck|file|union|center|binder') { return 'caja' }
    if ($t -match '\b(mini)?latas?\b|\btins?\b') { return 'lata' }
    if ($t -match '^pack\b(?!.*\bsobres?\b).*(caja|\bbox\b|colec|collection)') { return 'coleccion' }
    if ($t -match '^(sobre|pack)') { return 'sobre' }
    if ($t -match '\bmazo|baraja|\bdeck') { return 'mazo' }
    if ($t -match 'caja|\bbox\b|colecc|collection|maletin|calendar') { return 'coleccion' }
    if ($t -match 'sobre|booster') { return 'sobre' }
    return ''
}
function New-Producto($tienda, $id, [string]$nombre, [string]$variante, [string]$clase, $precio, $hay, $url, $img) {
    $nombre = ([Net.WebUtility]::HtmlDecode($nombre) -replace '<[^>]+>', '' -replace '\s+', ' ' -replace '\s*\|\s*Cartas Pok.mon(\s*\|.*)?$', '').Trim(' ', '*')
    $n = Get-Normal $nombre
    if ($tienda.filtro -and $n -notmatch $tienda.filtro) { return }
    $idioma = Get-Idioma (Get-Normal $variante) $n ([string]$tienda.idioma)
    $tipo = Get-Tipo $n (Get-Normal $clase) $idioma
    # Fichas que juntan sobre y caja: manda la opcion elegida.
    if ($tipo -and (Get-Normal $variante) -match '^(sobres?\b.*|pack)$') { $tipo = 'sobre' }
    # Algunas tiendas llaman "Booster" a la caja entera.
    elseif ($tipo -eq 'sobre' -and $n -notmatch 'sobre|pack' -and $precio -ge 25) { $tipo = 'caja' }
    if (-not $tipo -or $precio -le 0) { return }
    if ($variante -and $variante -ne 'Default Title') { $nombre = "$nombre ($variante)" }
    [pscustomobject][ordered]@{
        id = "$($tienda.id)-$id"; tienda = $tienda.id; nombre = $nombre; tipo = $tipo; idioma = $idioma
        precio = $precio; hay = [bool]$hay; url = $url; img = $img; h = ''
    }
}
function Read-Shopify($tienda) {
    $s = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $dominio = ([Uri]$tienda.url).Host
    $s.Cookies.Add((New-Object Net.Cookie('localization', 'ES', '/', $dominio)))
    # GitHub consulta desde EE. UU.: si la tienda respondiera en otra moneda, no nos sirve.
    $moneda = (Get-Json "$($tienda.url)/cart.js" $s).currency
    if ($moneda -ne 'EUR') { throw "la tienda responde en $moneda, no en euros" }
    foreach ($col in $tienda.colecciones) {
        for ($p = 1; $p -le 20; $p++) {
            $lista = @((Get-Json "$($tienda.url)/collections/$col/products.json?limit=250&page=$p&country=ES" $s).products)
            foreach ($a in $lista) {
                # Algunas tiendas repiten cada producto con el precio de otra region.
                if ($tienda.excluir -and @($a.tags) -contains $tienda.excluir) { continue }
                $img = ''
                if (@($a.images).Count -gt 0 -and $a.images[0].src) {
                    $img = [string]$a.images[0].src
                    $img += $(if ($img.Contains('?')) { '&' } else { '?' }) + 'width=200'
                }
                foreach ($v in $a.variants) {
                    $precio = [double]::Parse([string]$v.price, $Inv)
                    $url = "$($tienda.url)/products/$($a.handle)"
                    if (@($a.variants).Count -gt 1) { $url += "?variant=$($v.id)" }
                    New-Producto $tienda $v.id $a.title $v.title $a.product_type $precio $v.available $url $img
                }
            }
            if ($lista.Count -lt 250) { break }
        }
    }
}
function Read-Woo($tienda) {
    $s = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $padres = @{}
    for ($p = 1; $p -le 20; $p++) {
        $lista = @(Get-Json "$($tienda.url)/wp-json/wc/store/v1/products?category=$($tienda.categoria)&per_page=100&page=$p" $s)
        foreach ($a in $lista) {
            if (-not $a.id) { continue }
            if ($a.prices.currency_code -ne 'EUR') { throw "la tienda responde en $($a.prices.currency_code), no en euros" }
            $precio = [double]$a.prices.price / [Math]::Pow(10, [int]$a.prices.currency_minor_unit)
            $img = ''
            if (@($a.images).Count -gt 0) { $img = [string]$a.images[0].thumbnail }
            # Con opciones (idioma, sobre o caja) el precio de la ficha es solo el de la mas barata.
            if ($a.type -eq 'variable') { $padres["$($a.id)"] = @{ nombre = $a.name; url = $a.permalink; img = $img }; continue }
            New-Producto $tienda $a.id $a.name '' '' $precio $a.is_in_stock $a.permalink $img
        }
        if ($lista.Count -lt 100) { break }
    }
    $ids = @($padres.Keys | Sort-Object)
    for ($i = 0; $i -lt $ids.Count; $i += 20) {
        $grupo = @($ids | Select-Object -Skip $i -First 20) -join ','
        for ($p = 1; $p -le 10; $p++) {
            $lista = @(Get-Json "$($tienda.url)/wp-json/wc/store/v1/products?type=variation&parent=$grupo&per_page=100&page=$p" $s)
            foreach ($v in $lista) {
                $a = $padres["$($v.parent)"]
                if (-not $a) { continue }
                $precio = [double]$v.prices.price / [Math]::Pow(10, [int]$v.prices.currency_minor_unit)
                $opcion = ([Net.WebUtility]::HtmlDecode([string]$v.variation) -replace '[^:/,]+:\s*', '').Trim()
                New-Producto $tienda $v.id $a.nombre $opcion '' $precio $v.is_in_stock $a.url $a.img
            }
            if ($lista.Count -lt 100) { break }
        }
    }
}
# Precio mas alto que ha tenido en los ultimos 14 dias, segun su historial.
function Get-Referencia($p) {
    $limite = $Ahora - 14 * 86400
    $puntos = @(([string]$p.h) -split ',' | Where-Object { $_ })
    $max = 0.0
    for ($i = 0; $i -lt $puntos.Count; $i++) {
        $hasta = $Ahora
        if ($i + 1 -lt $puntos.Count) { $hasta = [long]($puntos[$i + 1] -split ':')[0] }
        $valor = [double]::Parse(($puntos[$i] -split ':')[1], $Inv)
        if ($hasta -ge $limite -and $valor -gt $max) { $max = $valor }
    }
    return $max
}
function Format-Euro($n) { return $n.ToString('0.00', $Inv).Replace('.', ',') + ' ' + [char]0x20AC }

# ---------- 1. Precios ----------
$dirDatos = Join-Path $Carpeta 'datos'
$rutaDatos = Join-Path $dirDatos 'datos.json'
$rutaAvisados = Join-Path $dirDatos 'avisados.json'
$tiendas = @(Read-Json (Join-Path $Carpeta 'tiendas.json') | ForEach-Object { $_ })
$expansiones = @(Read-Json (Join-Path $Carpeta 'expansiones.json') | ForEach-Object { $_ } | Where-Object { $_ })
$previo = Read-Json $rutaDatos
$antes = @{}
if ($previo) { foreach ($p in $previo.productos) { $antes[$p.id] = $p } }

$productos = New-Object Collections.ArrayList
$estado = @()
$fallidas = @{}
foreach ($t in $tiendas) {
    $err = ''
    $nuevos = @()
    if ($SinRed) {
        $nuevos = @($antes.Values | Where-Object { $_.tienda -eq $t.id })
    } else {
        try {
            if ($t.plataforma -eq 'shopify') { $nuevos = @(Read-Shopify $t) } else { $nuevos = @(Read-Woo $t) }
            if ($nuevos.Count -eq 0) { throw 'no ha devuelto ningun producto' }
        } catch {
            # Si una tienda falla se conservan sus ultimos precios, pero no generan avisos.
            $err = $_.Exception.Message
            $fallidas[$t.id] = $true
            $nuevos = @($antes.Values | Where-Object { $_.tienda -eq $t.id })
        }
    }
    $vistos = @{}
    foreach ($p in $nuevos) {
        if ($vistos[$p.id]) { continue }
        $vistos[$p.id] = $true
        if (-not $err -and -not $SinRed) {
            $a = $antes[$p.id]
            $punto = "${Ahora}:" + $p.precio.ToString('0.00', $Inv)
            if (-not $a) { $p.h = $punto }
            elseif ([Math]::Abs([double]$a.precio - $p.precio) -ge 0.005) {
                $p.h = (@(@($a.h -split ',') + $punto) | Select-Object -Last 20) -join ','
            } else { $p.h = $a.h }
        }
        $exp = ''
        $n = Get-Normal $p.nombre
        foreach ($x in $expansiones) { if ($n -match $x.patron) { $exp = $x.id; break } }
        $p | Add-Member -NotePropertyName exp -NotePropertyValue $exp -Force
        [void]$productos.Add($p)
    }
    $leida = $Ahora
    if ($err) { $leida = [long](@($previo.tiendas | Where-Object { $_.id -eq $t.id })[0].leida) }
    $estado += [pscustomobject][ordered]@{ id = $t.id; nombre = $t.nombre; url = $t.url; leida = $leida; error = $err; envio = $t.envio }
    Write-Host ("{0}: {1} productos, {2} disponibles {3}" -f $t.id, $vistos.Count, @($productos | Where-Object { $_.tienda -eq $t.id -and $_.hay }).Count, $err)
}
if ($fallidas.Count -eq $tiendas.Count) { throw 'Han fallado todas las tiendas; no se guarda nada.' }

if (-not (Test-Path $dirDatos)) { [void](New-Item -ItemType Directory $dirDatos) }
$lineas = @($productos | Sort-Object id | ForEach-Object { $_ | ConvertTo-Json -Compress }) -join ",`n"
$cab = @($estado | ForEach-Object { $_ | ConvertTo-Json -Compress }) -join ",`n"
$listaExp = @($expansiones | ForEach-Object { $_ | Select-Object id, nombre, grupo | ConvertTo-Json -Compress }) -join ",`n"
[IO.File]::WriteAllText($rutaDatos, "{`"actualizado`":$Ahora,`"tiendas`":[`n$cab`n],`"expansiones`":[`n$listaExp`n],`"productos`":[`n$lineas`n]}`n", $Utf8)

# ---------- 2. Avisos ----------
$alertas = @(Read-Json (Join-Path $dirDatos 'alertas.json') | ForEach-Object { $_ } | Where-Object { $_ -and $_.id })
$avisados = @{}
$av = Read-Json $rutaAvisados
if ($av) { foreach ($k in $av.PSObject.Properties) { $avisados[$k.Name] = [double]$k.Value } }
$nuevosAvisados = [ordered]@{}
$nombres = @{}
foreach ($t in $tiendas) { $nombres[$t.id] = $t.nombre }
$falloEnvio = $false

foreach ($al in $alertas) {
    $refs = @{}
    $palabras = @((Get-Normal ([string]$al.texto)) -split '\s+' | Where-Object { $_ })
    $aciertos = @(foreach ($p in $productos) {
        if ($al.producto) { if ($p.id -ne $al.producto) { continue } }
        else {
            if ($al.tipo) { if ($p.tipo -ne $al.tipo) { continue } }
            elseif ($p.tipo -eq 'sobre') { continue } # los sobres sueltos, solo si se piden
            if ($al.exp -and $p.exp -ne $al.exp) { continue }
            if ($al.idioma -and $p.idioma -ne $al.idioma) { continue }
            if ($al.tienda -and $p.tienda -ne $al.tienda) { continue }
            $n = Get-Normal $p.nombre
            $todas = $true
            foreach ($w in $palabras) { if (-not $n.Contains($w)) { $todas = $false; break } }
            if (-not $todas) { continue }
        }
        $clave = "$($al.id)|$($p.id)"
        if ($fallidas[$p.tienda]) {
            if ($avisados.ContainsKey($clave)) { $nuevosAvisados[$clave] = $avisados[$clave] }
            continue
        }
        $tope = [double]$al.max
        if ($al.bajada) {
            # Aviso automatico de bajadas: no hay limite fijo, sino un porcentaje.
            $refs[$p.id] = Get-Referencia $p
            $tope = $refs[$p.id] * (1 - [double]$al.bajada / 100)
        }
        if ($p.hay -and [double]$p.precio -le $tope) { $p }
    }) | Sort-Object { [double]$_.precio }
    $aciertos = @($aciertos | Where-Object { $_ })
    # Solo se avisa de lo nuevo o de lo que ha bajado mas desde el ultimo aviso.
    $novedad = @($aciertos | Where-Object {
        $c = "$($al.id)|$($_.id)"
        -not $avisados.ContainsKey($c) -or [double]$_.precio -lt $avisados[$c] - 0.005 })
    $enviado = $true
    if ($novedad.Count -gt 0) {
        $lin = @($novedad | Select-Object -First 5 | ForEach-Object { "$(Format-Euro ([double]$_.precio)) - $($_.nombre) [$($nombres[$_.tienda])]" })
        if ($novedad.Count -gt 5) { $lin += "... y $($novedad.Count - 5) mas en la app" }
        $titulo = "Desde $(Format-Euro ([double]$novedad[0].precio)) (tu limite: $(Format-Euro ([double]$al.max)))"
        $enlace = $novedad[0].url
        if ($al.bajada) {
            $novedad = @($novedad | Sort-Object { [double]$_.precio / $refs[$_.id] })
            $lin = @($novedad | Select-Object -First 8 | ForEach-Object {
                $pct = [Math]::Round(100 * (1 - [double]$_.precio / $refs[$_.id]))
                "-$pct%: $(Format-Euro ([double]$_.precio)) (antes $(Format-Euro $refs[$_.id])) - $($_.nombre) [$($nombres[$_.tienda])]" })
            if ($novedad.Count -gt 8) { $lin += "... y $($novedad.Count - 8) mas en la app" }
            $titulo = "Bajadas de precio: $($novedad.Count)"
            $enlace = $novedad[0].url
            if ($novedad.Count -gt 1 -and $env:GITHUB_REPOSITORY) {
                $g = $env:GITHUB_REPOSITORY -split '/'
                $enlace = "https://$($g[0]).github.io/$($g[1])/#bajadas"
            }
        }
        if ($env:NTFY_TOPIC) {
            $cuerpo = @{ topic = $env:NTFY_TOPIC.Trim(); title = $titulo; message = ($lin -join "`n"); click = $enlace; priority = 4; tags = @('moneybag') } | ConvertTo-Json
            try {
                [void](Invoke-RestMethod 'https://ntfy.sh' -Method Post -Body $Utf8.GetBytes($cuerpo) -ContentType 'application/json; charset=utf-8' -TimeoutSec 30)
                Write-Host "Aviso enviado ($($novedad.Count) productos)"
            } catch { $enviado = $false; $falloEnvio = $true; Write-Warning "No se pudo enviar un aviso: $($_.Exception.Message)" }
        } else { $enviado = $false; Write-Host "[sin NTFY_TOPIC] $titulo`n  $($lin -join "`n  ")" }
    }
    foreach ($p in $aciertos) {
        $c = "$($al.id)|$($p.id)"
        $esNuevo = @($novedad | Where-Object { $_.id -eq $p.id }).Count -gt 0
        if (-not $esNuevo) { $nuevosAvisados[$c] = $avisados[$c] }
        elseif ($enviado) { $nuevosAvisados[$c] = [double]$p.precio }
        elseif ($avisados.ContainsKey($c)) { $nuevosAvisados[$c] = $avisados[$c] }
    }
}
$txt = '{}'
if ($nuevosAvisados.Count -gt 0) { $txt = [pscustomobject]$nuevosAvisados | ConvertTo-Json }
[IO.File]::WriteAllText($rutaAvisados, "$txt`n", $Utf8)
if ($falloEnvio) { Write-Host '::warning::Algun aviso no se pudo enviar; se reintentara en la proxima pasada.' }
