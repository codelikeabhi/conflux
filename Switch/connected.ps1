# Windows PowerShell 5.1. Query paired endpoints only, never open a GATT connection.
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Devices.Bluetooth.BluetoothDevice,Windows.Devices.Bluetooth,ContentType=WindowsRuntime]
$null = [Windows.Devices.Bluetooth.BluetoothLEDevice,Windows.Devices.Bluetooth,ContentType=WindowsRuntime]
$null = [Windows.Devices.Enumeration.DeviceInformation,Windows.Devices.Enumeration,ContentType=WindowsRuntime]
$results = [Windows.Devices.Enumeration.DeviceInformationCollection,Windows.Devices.Enumeration,ContentType=WindowsRuntime]
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1
$method = $asTask.MakeGenericMethod($results)
$queries = @(
    [Windows.Devices.Bluetooth.BluetoothLEDevice]::GetDeviceSelectorFromConnectionStatus('Connected')
    [Windows.Devices.Bluetooth.BluetoothDevice]::GetDeviceSelectorFromConnectionStatus('Connected')
)
while ([Console]::ReadLine() -eq 'list') {
    $items = @()
    foreach ($query in $queries) {
        $op = [Windows.Devices.Enumeration.DeviceInformation]::FindAllAsync($query)
        $task = $method.Invoke($null, @($op))
        if (!$task.Wait(4000)) { throw "Bluetooth enumeration timed out" }
        foreach ($device in $task.Result) {
            if ($device.Pairing.IsPaired) {
                $items += @{ ID = $device.Id; Name = $device.Name }
            }
        }
    }
    [Console]::WriteLine((ConvertTo-Json -InputObject $items -Compress))
}
