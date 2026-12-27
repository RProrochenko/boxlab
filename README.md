![Packer](https://img.shields.io/badge/Packer-1.16.0-02A8EF?logo=packer&logoColor=white)
![Vagrant](https://img.shields.io/badge/Vagrant-2-1868F2?logo=vagrant&logoColor=white)
![VirtualBox](https://img.shields.io/badge/VirtualBox-7.0%2B-183A61?logo=virtualbox&logoColor=white)
![Rocky Linux](https://img.shields.io/badge/Rocky_Linux-10-10B981?logo=rockylinux&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-26.04-E95420?logo=ubuntu&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-11-0078D4?logo=windows&logoColor=white)
![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)

---

# Локальна лабораторія віртуальних машин: Packer + Vagrant + VirtualBox

## Мета

Автоматизоване середовище для складання власних образів ОС і розгортання з них тестових стендів на локальному хості — від ISO до готової до роботи машини без ручних дій.

Packer збирає box з ISO-образу, Vagrant піднімає з нього машини за описом у `machines/<os>/machine.json`.

---

## Стенди

| Каталог | Гостьова ОС | Комунікатор |
|---|---|---|
| `machines/ubuntu26` | Ubuntu 26.04 | SSH |
| `machines/rocky10` | Rocky Linux 10 | SSH |
| `machines/win10` | Windows 10 | WinRM |
| `machines/win11` | Windows 11 | WinRM |
| `machines/winserver2025` | Windows Server 2025 | WinRM |
| `machines/_skeleton` | Заготовка для нової ОС | SSH |

---

## Вимоги

- [Oracle VirtualBox](https://www.virtualbox.org/wiki/Downloads)
- [HashiCorp Packer](https://developer.hashicorp.com/packer/install)
- [HashiCorp Vagrant](https://developer.hashicorp.com/vagrant/downloads)


Тестування проводилось на Windows 11 x64; на інших ОС робота не перевірялася.

---

## Швидкий старт

```powershell
.\build.ps1                          # зібрати box (інтерактивний вибір ОС)
vagrant up ubuntu26
vagrant ssh ubuntu26
vagrant destroy -f ubuntu26
```

Задає boxlab робочою папкою Vagrant за замовчуванням.
```powershell
setx VAGRANT_CWD "C:\path\to\folder\boxlab"
```
---

## Відома проблема: повільна збірка на Windows 10/11

**Проблема.** Збірка триває надто довго або завершується помилкою `Timeout waiting for SSH`. Можлива причина: Windows обмежує споживання CPU процесом віртуальної машини, щоб економити електроенергію.

**Рішення.** Вимкнути це обмеження в PowerShell від імені адміністратора і запустити збірку знову:

```powershell
powercfg /powerthrottling disable /path "C:\Program Files\Oracle\VirtualBox\VBoxHeadless.exe"
```

---

## Розділи документації

| Розділ | Про що |
|---|---|
| [Збірка box](docs/build.md) | `build.ps1`, ручний `packer init/validate/build`, реєстрація box |
| [Опис машини `machine.json`](docs/machine-json.md) | Повний перелік полів, значення за замовчуванням, правила перевірки |
| [Запуск машин](docs/machines.md) | Динамічні інстанси за суфіксом, паралельний запуск |
| [Мережа `boxlab`](docs/network.md) | Спільна мережа `172.16.56.0/24`, адреси, hosts у Linux-гостях, ключ між машинами |
| [SSH-конфіг для IDE](docs/ssh.md) | Автоекспорт у `~/.ssh/config.d/` для VS Code та інших клієнтів |
| [Стенд Windows 11](docs/windows.md) | WinRM, `Autounattend.xml`, UEFI + TPM, відмінності від SSH-машин |
| [Додати нову ОС](docs/add-os.md) | Покроково: JSON, автоінсталяція, шаблон Packer |
| [Типові операції](docs/operations.md) | Шпаргалка команд і що робити після змін конфігурації |

---

## Структура репозиторію

```
.
├── build.ps1                     # Інтерактивна збірка box: init → validate → build → box add
├── Vagrantfile                   # Читає machines/*/machine.json, реєструє машини, мережу boxlab і ssh-config тригери
├── .gitattributes                # Правила кінців рядків для файлів репозиторію
├── .gitignore
├── LICENSE
├── README.md
│
├── machines/                     # Каталог на кожну ОС — усе про неї лежить разом
│   ├── _skeleton/
│   │   ├── _skeleton.pkr.hcl
│   │   └── machine.example.json
│   └── <os>/
│       ├── machine.json          # Опис VM для Vagrant; шаблон Packer теж читає його
│       ├── <os>.pkr.hcl          # Шаблон збірки образу
│       └── http/                 # Сценарій автоінсталяції:
│                                 # cloud-init autoinstall, kickstart — роздаються по HTTP;
│                                 # Autounattend.xml — пакується в окремий ISO
│
├── ssh/                          # Ключова пара для доступу в гостьові ОС по SSH
│   ├── private-key
│   └── private-key.pub
│
└── docs/                         # Документація
```

Що робити після зміни кожного з цих файлів — [Типові операції](docs/operations.md).

Кожен шаблон `machines/<os>/<os>.pkr.hcl` розбитий на два блоки:

- **Блок 1 — змінні.** Посилання на ISO, ресурси збірки, список пакетів та інші значення, специфічні для цієї ОС. Це єдине, що редагують, налаштовуючи стенд.
- **Блок 2 — механіка збірки.** Опис віртуальної машини і кроків Packer. У `_skeleton`, `ubuntu26` і `rocky10` цей блок однаковий; у `win11.pkr.hcl` він власний, бо Windows підключається по WinRM і отримує сценарій інсталяції з окремого ISO — див. [Стенд Windows 11](docs/windows.md).

`box_name` і `hostname` шаблон читає з сусіднього `machine.json`, тому серед змінних їх немає.

---

## Ліцензія

MIT — див. [LICENSE](LICENSE).
