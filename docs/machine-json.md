[← README](../README.md)

# Опис машини `machine.json`

Один файл на машину: `machines/<os>/machine.json`. Його читають усі три компоненти:

- `Vagrantfile` — реєструє з нього машину і перевіряє всі поля;
- `machines/<os>/<os>.pkr.hcl` — бере з нього `box.name` і `hostname`;
- `build.ps1` — бере `os`, `name`, `box.name`, а для машини з `http/Autounattend.xml` ще `hostname`, `winrm.username` і `winrm.password`.

Невідомий ключ верхнього рівня зупиняє будь-яку команду Vagrant з повідомленням `unknown settings`.

## Поля

| Поле | Тип | За замовчуванням | Правила |
|---|---|---|---|
| `os` | рядок | — | `^[a-zA-Z0-9][a-zA-Z0-9_-]*$`. За правилом іменування дорівнює назві каталогу `machines/<os>/`; `Vagrantfile` і `build.ps1` цього не перевіряють. Для машини з `http/Autounattend.xml` має збігатися з `local.os` у шаблоні Packer: з нього `build.ps1` і шаблон складають ім'я `builds/unattend-<os>.iso` |
| `name` | рядок | — | `^[a-zA-Z0-9][a-zA-Z0-9_-]*$`; унікальне серед усіх машин; це ім'я передається командам Vagrant |
| `hostname` | рядок | значення `name` | 1-63 символи: літери, цифри, дефіси всередині; унікальний серед усіх машин |
| `guest` | рядок | не задається | Передається в `config.vm.guest`. Для `windows` довжина `hostname` не більша за 15 символів |
| `communicator` | рядок | `ssh` | Лише `ssh` або `winrm` |
| `ssh` | мапа | — | Обов'язкова і непорожня при `communicator: "ssh"`; при `winrm` її наявність — помилка |
| `winrm` | мапа | не задається | Дозволена лише при `communicator: "winrm"` |
| `cpus` | ціле | `2` | Більше нуля |
| `memory` | ціле | `2048` | Більше нуля |
| `autostart` | булеве | `false` | Чи піднімати машину командою `vagrant up` без аргументів |
| `primary` | булеве | `false` | Не більше однієї машини з `true` на весь репозиторій |
| `synced_folder` | булеве | `true` | `false` вимикає спільну папку `/vagrant` |
| `ssh_config_export` | булеве | `true` | Експорт запису в `~/.ssh/config.d/`; діє лише при `communicator: "ssh"` |
| `network` | мапа | не задається | Дозволений лише ключ `ip` |
| `box` | мапа | — | Обов'язкова і непорожня |

### Вкладена мапа `network`

| Ключ | Тип | Правила |
|---|---|---|
| `ip` | рядок | Адреса в `172.16.56.2`–`172.16.56.254`, без ведучих нулів, унікальна серед машин. Без ключа адресу видає реєстр. Для динамічних інстансів ігнорується. Див. [Мережа `boxlab`](network.md) |

### Вкладена мапа `ssh`

Дозволені ключі: `username`, `private_key_path`, `public_key_path`, `insert_key`. Будь-який інший ключ — помилка.

| Ключ | Тип | Правила |
|---|---|---|
| `username` | рядок | Обов'язковий, непорожній; має збігатися з `local.username` у шаблоні Packer |
| `private_key_path` | рядок | Обов'язковий, непорожній; шлях відносно кореня репозиторію |
| `public_key_path` | рядок | Обов'язковий, непорожній |
| `insert_key` | булеве | Необов'язковий |

`Vagrantfile` передає в Vagrant `username`, `insert_key` і `private_key_path`. `public_key_path` він перевіряє, але нікуди не передає: шаблон Packer читає `ssh/private-key.pub` за фіксованим шляхом від кореня репозиторію.

### Вкладена мапа `winrm`

| Ключ | Тип | Використання |
|---|---|---|
| `username` | рядок | `Vagrantfile` передає в `config.winrm.username`; `build.ps1` підставляє в `Autounattend.xml` |
| `password` | рядок | `build.ps1` підставляє в `Autounattend.xml`. `Vagrantfile` його не читає — у Vagrant лишається типовий пароль |

Якщо ключ не заданий, `build.ps1` підставляє `vagrant`.

### Вкладена мапа `box`

Дозволені ключі: `name`, `resources`.

| Ключ | Тип | Правила |
|---|---|---|
| `name` | рядок | Обов'язковий, непорожній. Ім'я box у Vagrant і ім'я файлу, який створює `build.ps1` |
| `resources` | мапа | Лише ключі `cpus` і `memory` |

### Порядок застосування ресурсів

Значення за замовчуванням → `box.resources` → однойменні поля верхнього рівня. Тобто `cpus` у корені файлу перекриває `box.resources.cpus`.

## Приклади

SSH-машина:

```json
{
  "os": "ubuntu26",
  "name": "ubuntu26",
  "hostname": "ubuntu-dev",
  "guest": "ubuntu",
  "communicator": "ssh",
  "autostart": false,
  "primary": false,
  "synced_folder": false,
  "ssh": {
    "username": "user",
    "private_key_path": "ssh/private-key",
    "public_key_path": "ssh/private-key.pub",
    "insert_key": false
  },
  "box": {
    "name": "ubuntu-26.04-rpr-virtualbox",
    "resources": {
      "cpus": 4,
      "memory": 8192
    }
  }
}
```

WinRM-машина:

```json
{
  "os": "win11",
  "name": "win11",
  "hostname": "win11",
  "guest": "windows",
  "communicator": "winrm",
  "autostart": false,
  "primary": false,
  "synced_folder": false,
  "winrm": {
    "username": "vagrant"
  },
  "box": {
    "name": "win11",
    "resources": {
      "cpus": 4,
      "memory": 8192
    }
  }
}
```

## Далі

- [Додати нову ОС](add-os.md)
- [Стенд Windows 11](windows.md)
- [Типові операції](operations.md)
