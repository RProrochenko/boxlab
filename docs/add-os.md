[← README](../README.md)

# Додати нову ОС

На прикладі `debian13`. Заготовка `machines/_skeleton/` розрахована на машину з SSH-комунікатором і автоінсталяцією через HTTP. Для Windows-гостя за основу береться `machines/win11/` — див. [Стенд Windows 11](windows.md).

**1. Каталог машини** — скопіюйте заготовку і перейменуйте два файли:

```powershell
cp -r machines/_skeleton machines/debian13
mv machines/debian13/_skeleton.pkr.hcl machines/debian13/debian13.pkr.hcl
mv machines/debian13/machine.example.json machines/debian13/machine.json
```

**2. Опис машини** — у `machines/debian13/machine.json` замініть `os`, `name`, `hostname` та `box.name`. Робіть це першим: шаблон Packer читає цей файл, і без нього не пройде навіть `packer validate`. Повний перелік полів — [Опис машини `machine.json`](machine-json.md).

**3. Файл автоінсталяції** — `machines/debian13/http/preseed.pkrtpl.hcl` (або `user-data` / `.ks` залежно від сімейства). Шаблон отримує три параметри: `hostname`, `username`, `authorized_key`. Він має налаштувати вхід по SSH-ключу і `NOPASSWD` для sudo — інакше Packer не під'єднається і збірка завершиться по таймауту `ssh_timeout` (30 хвилин).

**4. Шаблон Packer**

Заповніть перший блок шаблону — змінні (`locals`); другий блок змінювати не потрібно:

| Поле | Що вписати |
|---|---|
| `os` | має збігатися з назвою каталогу `machines/<os>/` |
| `username` | користувач у гостьовій ОС; має збігатися зі `ssh.username` у `machine.json` |
| `guest_os_type` | тип VirtualBox; список: `VBoxManage list ostypes` |
| `iso_url` | URL образу (як у `ubuntu26`) або шлях до вже завантаженого файлу: абсолютний, відносно каталогу машини `machines/<os>/` чи від кореня репозиторію через `${local.root}` |
| `iso_checksum` | пряма сума `sha256:<сума>` або `file:https://.../CHECKSUM` |
| `cpus`, `memory`, `disk_size`, `headless` | ресурси збірки |
| `autoinstall_path`, `autoinstall_file` | шлях, за яким Packer віддає файл автоінсталяції, і його ім'я в `machines/<os>/http/` |
| `boot_command` | послідовність клавіш у завантажувачі |
| `provision` | команди, які виконуються в гостьовій ОС після інсталяції |

`box_name` і `hostname` вписувати не треба — вони читаються з сусіднього `machine.json`.

У `_skeleton.pkr.hcl` для `boot_command` і `provision` є закоментовані зразки для двох сімейств: Debian/Ubuntu і RHEL/Rocky.

**5. Зібрати:** `.\build.ps1` → вибрати `debian13`.

**Правило іменування:** значення `os` = назва каталогу `machines/<os>/`. Решта шляхів усередині каталогу фіксовані: `machine.json`, `<os>.pkr.hcl`, `http/`.

При `headless = false` вікно VirtualBox показується під час збірки.

## Далі

- [Опис машини `machine.json`](machine-json.md)
- [Збірка box](build.md)
- [Запуск машин](machines.md)
