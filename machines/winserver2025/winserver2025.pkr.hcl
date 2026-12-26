packer {
  required_plugins {
    virtualbox = { source = "github.com/hashicorp/virtualbox", version = "1.1.5" }
    vagrant    = { source = "github.com/hashicorp/vagrant", version = "1.1.7" }
  }
}

# ═══════════════════════════════════════════════════════════════
#  НАЛАШТУВАННЯ ОС — заповніть цей блок
#
#  УВАГА, відмінність від інших ОС у цьому репозиторії:
#  нижній блок ТУТ ТЕЖ довелося змінити (не лише locals), бо Windows-гість
#  використовує WinRM замість SSH і Autounattend.xml на окремому DVD замість
#  HTTP + boot_command. Інсталяція офіційна: UEFI + TPM 2.0 + Secure Boot,
#  без LabConfig-обходів. Дивіться http/Autounattend.xml — там GPT-розмітка
#  диска і ввімкнення WinRM при першому вході.
#
#  Як Autounattend.xml потрапляє в гостя:
#  Packer збирає другий ISO (cd_content) лише через зовнішні oscdimg/mkisofs/
#  xorriso, а дискету Windows Setup під UEFI не бачить. Тому build.ps1 перед
#  запуском Packer сам рендерить шаблон і пише builds/unattend-winserver2025.iso
#  штатним IMAPI2 (є в кожній Windows), а блок vboxmanage нижче чіпляє цей ISO
#  другим DVD. Windows Setup знаходить Autounattend.xml у корені будь-якого
#  диска при завантаженні.
#
#  Порядок дій:
#    1. Завантажте ISO Windows Server 2025 (English) з Microsoft Evaluation Center
#       у _iso/26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_en-us.iso. Порахуйте його sha256:
#       Get-FileHash <шлях-до-iso> -Algorithm SHA256
#    2. Впишіть локальний шлях у iso_url і суму в iso_checksum нижче.
#       Packer не завантажує файл повторно — просто читає його з диска.
#    3. Редакцію в Autounattend.xml обрано за індексом: 2 = Standard
#       (Desktop Experience). Мова там en-US — має збігатися з мовою ISO.
#    4. Збирайте ТІЛЬКИ через .\build.ps1 — прямий `packer build` не створить
#       unattend-ISO, і інсталятор зупиниться на ручному виборі мови.
# ═══════════════════════════════════════════════════════════════

locals {
  os = "winserver2025"

  # Обліковка, під якою Packer провіжнить образ і Vagrant згодом ходить по WinRM.
  # Має збігатися з winrm.username у machine.json поруч (build.ps1 бере ім'я
  # і пароль саме звідти, коли рендерить Autounattend.xml).
  username       = "vagrant"
  admin_password = "vagrant" # Vagrantfile проєкту не читає пароль з JSON — у нього дефолт "vagrant".

  # --- Образ ---
  # Перевірте актуальну назву командою: VBoxManage list ostypes
  # Якщо у списку є окремий тип для Windows Server 2025 — можна вказати його.
  guest_os_type = "Windows2022_64"

  # ISO вже завантажений локально — шлях до файлу замість URL.
  # Абсолютний шлях або відносний від цього каталогу (machines/winserver2025/).
  # Приклад: "C:/Users/you/Downloads/WindowsServer2025.iso"
  iso_url      = "${local.root}/_iso/26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_en-us.iso"
  # sha256 локального файлу: Get-FileHash <шлях> -Algorithm SHA256
  iso_checksum = "sha256:7B052573BA7894C9924E3E87BA732CCD354D18CB75A883EFA9B900EA125BFD51"

  # --- Ресурси збірки ---
  cpus      = 1 # VirtualBox 7.2 поверх Hyper-V: з кількома ядрами інсталяція win10 зависала
  memory    = 8192
  disk_size = 65000 # Windows Server вимагає суттєво більше місця, ніж Linux-стенди
  headless  = false # для першої збірки лишіть false — легше зловити збій автоінсталяції

  # --- Похідне, не чіпати ---
  dir      = abspath(path.root)
  root     = abspath("${path.root}/../..")
  cfg      = jsondecode(file("${local.dir}/machine.json"))
  box_name = local.cfg.box.name
  hostname = try(local.cfg.hostname, local.cfg.name)

  # ISO з Autounattend.xml, який створює build.ps1 (шлях узгоджено з ним).
  unattend_iso = "${local.root}/builds/unattend-${local.os}.iso"
}

# ═══════════════════════════════════════════════════════════════
#  Windows-специфічна механіка: WinRM-комунікатор + другий DVD з Autounattend.xml
#  замість HTTP + SSH, які використовує решта ОС у цьому репозиторії.
# ═══════════════════════════════════════════════════════════════

source "virtualbox-iso" "vm" {
  vm_name       = local.box_name
  guest_os_type = local.guest_os_type
  iso_url       = local.iso_url
  iso_checksum  = local.iso_checksum

  cpus      = local.cpus
  memory    = local.memory
  disk_size = local.disk_size
  headless  = local.headless

  output_directory     = "${local.root}/builds/packer-${local.os}"
  # Packer підчепить VBoxGuestAdditions.iso окремим DVD (SATA port 14),
  # а provisioner нижче встановить їх у гостя. Без Guest Additions Vagrant
  # лається на кожному `up`, не працюють спільні папки й коректне вимкнення.
  guest_additions_mode  = "attach"

  # Явно SATA для диска й ISO: під EFI це доречніше за IDE, і контролер
  # гарантовано існує під іменем "SATA" (саме так його називає плагін —
  # без слова "Controller"), щоб нижче чіпляти до нього unattend-ISO.
  hard_drive_interface = "sata"
  iso_interface        = "sata"
  # Плагін розкладає пристрої по SATA так: диск — port 0, інсталяційний ISO —
  # port 13, guest additions — 14, cd_files — 15. Тому портів має бути з запасом
  # (максимум VirtualBox — 30), інакше порти 13+ поза межами контролера.
  sata_port_count      = 30

  # Windows Server 2025: UEFI + TPM 2.0 + Secure Boot (потрібен VirtualBox 7.0+).
  # Команди виконуються після створення VM і підключення інсталяційного ISO,
  # до першого запуску. Диск у Autounattend.xml розмічено як GPT — вимога UEFI.
  # Останній рядок чіпляє unattend-ISO другим DVD.
  firmware = "efi"
  vboxmanage = [
    ["modifyvm",      "{{.Name}}", "--tpm-type", "2.0"],
    ["modifynvram",   "{{.Name}}", "inituefivarstore"],
    ["modifynvram",   "{{.Name}}", "enrollmssignatures"],
    ["modifynvram",   "{{.Name}}", "enrollorclpk"],
    ["modifynvram",   "{{.Name}}", "secureboot", "--enable"],
    ["storageattach", "{{.Name}}", "--storagectl", "SATA", "--port", "1", "--device", "0", "--type", "dvddrive", "--medium", local.unattend_iso],
  ]

  # Після інсталяції та провіжну (VM уже вимкнена) відчіпляємо unattend-ISO,
  # щоб він не потрапив у бокс: інакше імпортована VM шукала б цей файл на
  # хості й `vagrant up` падав би, щойно ISO видалили. StepRemoveDevices
  # плагіна знімає лише те, що чіпляв сам Packer, — наш DVD треба знімати тут.
  # Виконується перед export, тож бокс виходить чистим.
  vboxmanage_post = [
    ["storageattach", "{{.Name}}", "--storagectl", "SATA", "--port", "1", "--device", "0", "--type", "dvddrive", "--medium", "none"],
  ]

  communicator   = "winrm"
  winrm_username = local.username
  winrm_password = local.admin_password
  winrm_timeout  = "1h" # перша інсталяція Windows + оновлення можуть бути довгими

  # Єдина ручна дія, яку емулюємо: підтвердити "Press any key to boot from CD".
  # Під UEFI запит з'являється лише через ~10 с після старту VM, тому тиснемо
  # пробіл щосекунди (приблизно 5–20 с), а не один раз.
  boot_wait    = "5s"
  boot_command = [for i in range(14) : "<spacebar><wait>"]

  shutdown_command = "shutdown /s /t 0 /f /d p:4:1"
  shutdown_timeout  = "30m"
}

build {
  sources = ["source.virtualbox-iso.vm"]

  # Мінімальний провіжн: приберіть/розширте під свої потреби —
  # аналог блоку "provision" в інших ОС, тільки команди PowerShell/cmd.
  provisioner "windows-shell" {
    inline = [
      "winrm quickconfig -q",
      "netsh advfirewall firewall add rule name=\"WinRM-HTTP\" dir=in localport=5985 protocol=TCP action=allow profile=any"
    ]
  }

  post-processor "vagrant" {
    output = "${local.root}/builds/${local.box_name}.box"
  }
}
