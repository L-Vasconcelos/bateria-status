# Mostra a bateria dos dispositivos Bluetooth conectados (somente leitura).
$bateria   = '{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2'
$conectado = '{83DA6326-97A6-4088-9453-A1923F573B29} 15'

Get-PnpDevice -PresentOnly -Class Bluetooth |
    Where-Object { $_.InstanceId -match '^BTH(LE|ENUM)\\DEV_' } |
    ForEach-Object {
        $nivel = (Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName $bateria -ErrorAction SilentlyContinue).Data
        $ligado = (Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName $conectado -ErrorAction SilentlyContinue).Data
        if ($ligado -and $null -ne $nivel) {
            [pscustomobject]@{ Dispositivo = $_.FriendlyName; Bateria = "$nivel%" }
        }
    } |
    Sort-Object Dispositivo |
    Format-Table -AutoSize
