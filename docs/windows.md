[← README](../README.md)

# Стенд Windows 11

Машина `machines/win11` відрізняється від SSH-стендів способом зв'язку, доставкою сценарію автоінсталяції та налаштуваннями VM.

| | `win11` | `ubuntu26`, `rocky10` |
|---|---|---|
| Комунікатор | WinRM | SSH |
| Сценарій автоінсталяції | `http/Autounattend.xml`, запакований в окремий ISO | `http/*.pkrtpl.hcl`, роздача по HTTP |
| Прошивка VM | `firmware = "efi"`, TPM 2.0, Secure Boot | За замовчуванням |
| Інтерфейс дисків | `sata`, `sata_port_count = 30` | За замовчуванням |
| Guest Additions | `guest_additions_mode = "attach"` | `disable` |
| Спосіб збірки | Тільки `.\build.ps1` | `.\build.ps1` або `packer build` |

## Підготовка до збірки

У першому блоці — змінних (`locals`) — файлу `machines/win11/win11.pkr.hcl`:

1. `iso_url` — шлях до вже завантаженого ISO-образу Windows 11 на диску. Приймається абсолютний шлях, шлях відносно каталогу машини `machines/win11/` або шлях від кореня репозиторію через `${local.root}`. Розділювач — прямий слеш:

   ```hcl
   iso_url = "C:/Users/you/Downloads/Win11_25H2_x64.iso"
   ```

   Packer читає такий файл з диска і не завантажує його повторно.

2. `iso_checksum` — сума цього файлу у форматі `sha256:<сума>`:

   ```powershell
   Get-FileHash <шлях-до-iso> -Algorithm SHA256
   ```

3. `username` і `admin_password` — облікові дані, під якими Packer підключається по WinRM після інсталяції. Саму обліковку в гостьовій ОС створює `Autounattend.xml` зі значень `winrm.username` і `winrm.password` з `machines/win11/machine.json` (типово `vagrant`), які підставляє `build.ps1`. Обидві пари значень мають збігатися: `local.username` з `winrm.username`, `local.admin_password` з `winrm.password`.
4. `cpus`, `memory`, `disk_size`, `headless` — ресурси збірки.

Збірка виконується командою `.\build.ps1` — див. [Збірка box](build.md). Прямий `packer build` не створює ISO з `Autounattend.xml`, тому збірка через нього не проходить.

`build.ps1` створює unattend-ISO лише для машини, у каталозі якої лежить `http/Autounattend.xml`. Якщо цього файлу немає, а `machine.json` містить `communicator: "winrm"` або `guest: "windows"`, скрипт виводить попередження і продовжує збірку без unattend-ISO; шаблон, що посилається на `local.unattend_iso`, тоді обривається на кроці `vboxmanage`.

## Що робить шаблон

- **Прошивка та безпека.** `firmware = "efi"`; блок `vboxmanage` вмикає TPM 2.0, ініціалізує сховище UEFI-змінних, завантажує сигнатури Microsoft і Oracle PK, вмикає Secure Boot.
- **Диски.** `hard_drive_interface` та `iso_interface` — `sata`, `sata_port_count = 30`. Плагін розкладає пристрої по портах SATA: диск — 0, інсталяційний ISO — 13, Guest Additions — 14, `cd_files` — 15.
- **Unattend-ISO.** Підключається до порту 1 перед першим запуском VM, відключається в `vboxmanage_post` перед експортом, щоб у box не лишилося посилання на файл хоста.
- **Комунікатор.** `winrm` з таймаутом `1h`; облікові дані — з `local.username` і `local.admin_password`.
- **Завантаження.** `boot_wait = "5s"`, `boot_command = ["<spacebar>"]` — підтвердження запиту «Press any key to boot from CD».
- **Вимкнення.** `shutdown /s /t 0 /f /d p:4:1`, таймаут `30m`.
- **Guest Additions.** `guest_additions_mode = "attach"` підключає їхній ISO окремим DVD. Команд встановлення Guest Additions у блоці `build` немає.
- **Провіжн.** Блок `windows-shell`: `winrm quickconfig -q` і правило брандмауера `WinRM-HTTP` на вхідний TCP 5985 для всіх профілів.

## Autounattend.xml

`machines/win11/http/Autounattend.xml` — сценарій, за яким Windows Setup виконує інсталяцію без участі людини: розмічає диск, обирає редакцію з образу, приймає ліцензію, створює локальну обліковку, пропускає екрани OOBE і вмикає WinRM при першому вході.

Windows Setup шукає цей файл у корені кожного підключеного носія, тому `build.ps1` пакує його в окремий ISO і підключає до VM другим DVD. Передати сценарій по HTTP, як у стендах `ubuntu26` і `rocky10`, Windows Setup не дозволяє.

`build.ps1` підставляє в шаблон значення з `machine.json` і зберігає результат у UTF-8 без BOM.

| Плейсхолдер | Джерело | Де використовується |
|---|---|---|
| `${hostname}` | `hostname` або `name` | `ComputerName` у проході `specialize` |
| `${username}` | `winrm.username`, типово `vagrant` | Локальна обліковка в `Administrators`, `AutoLogon` |
| `${admin_password}` | `winrm.password`, типово `vagrant` | Пароль обліковки та `AutoLogon`; зберігається у відкритому вигляді (`PlainText`) |

### Що звірити перед збіркою

**Редакція.** `ImageInstall/OSImage/InstallFrom/MetaData` містить ключ `/IMAGE/NAME` зі значенням `Windows 11 Pro`. Один `install.wim` містить кілька редакцій; перелік виводить:

```powershell
dism /Get-WimInfo /WimFile:<шлях-до-розпакованого-iso>\sources\install.wim
```

**Мова.** `SetupUILanguage/UILanguage` і `UILanguage` мають збігатися з мовою ISO (у поточному файлі — `uk-UA`). `InputLocale`, `SystemLocale`, `UserLocale` встановлені в `en-US` і від мови образу не залежать.

### Розмітка диска

Диск 0 очищається (`WillWipeDisk`) і розмічається під GPT:

| Розділ | Тип | Розмір | Формат |
|---|---|---|---|
| 1 | EFI | 260 МБ | FAT32, мітка `System` |
| 2 | MSR | 16 МБ | — |
| 3 | Primary | решта диска | NTFS, мітка `Windows`, літера `C` |

Windows встановлюється на розділ 3. `AcceptEula` — `true`, вікно введення ключа продукту не показується. Обхідні ключі реєстру для вимог Windows 11 не використовуються: VM створюється з UEFI, TPM 2.0 і Secure Boot.

### Прохід `oobeSystem`

- Створюється локальна обліковка `${username}` у групі `Administrators`.
- `AutoLogon` увімкнено на 10 входів — саме він запускає команди першого входу.
- Екрани OOBE пропускаються: EULA, реєстрація OEM, онлайн-акаунт, налаштування Wi-Fi; `NetworkLocation` — `Work`, `ProtectYourPC` — `3`.

### `FirstLogonCommands`

| № | Команда |
|---|---|
| 1 | `Set-ExecutionPolicy Unrestricted -Force` |
| 2 | `Get-NetConnectionProfile \| Set-NetConnectionProfile -NetworkCategory Private` |
| 3 | `winrm quickconfig -quiet` |
| 4 | `winrm set winrm/config/service/auth '@{Basic="true"}'` |
| 5 | `winrm set winrm/config/service '@{AllowUnencrypted="true"}'` |
| 6 | Правило брандмауера `WinRM-HTTP`: вхідний TCP 5985, профіль `any` |
| 7 | `LocalAccountTokenFilterPolicy = 1` у `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System` |
| 8 | Вимкнення запланованого завдання `\Microsoft\Windows\Server Manager\ServerManager` |

Команда 2 переводить мережевий профіль у `Private`: `winrm quickconfig` не налаштовує службу в профілі `Public`. NAT-адаптер після імпорту box отримує новий MAC, тому Windows визначає мережу як нову — звідси і профіль `any` у правилі брандмауера.

Remote Desktop цей сценарій не вмикає.

## Підключення до готової машини

```powershell
vagrant up win11
vagrant powershell win11
vagrant winrm-config win11
```


## Мережа `boxlab`

`win11` отримує другий адаптер зі статичною адресою з реєстру, а провіжн `boxlab-windows` додає правило брандмауера `boxlab-icmp-in` для вхідного ICMPv4 echo. Файл hosts гостя не змінюється, тому інші машини `win11` бачить лише за IP. Подробиці — [Мережа `boxlab`](network.md).

## Далі

- [Збірка box](build.md)
- [Опис машини `machine.json`](machine-json.md)
- [Типові операції](operations.md)
