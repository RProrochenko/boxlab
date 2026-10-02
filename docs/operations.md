[← README](../README.md)

# Типові операції

```powershell
# Стан машин
vagrant status
vagrant status ubuntu26-test1        # для динамічного інстансу ім'я обов'язкове
vagrant global-status --prune        # усі машини на хості

# Життєвий цикл
vagrant up ubuntu26
vagrant up ubuntu26 rocky10          # кілька машин — піднімаються паралельно
vagrant up --no-parallel ubuntu26 rocky10
vagrant halt ubuntu26
vagrant reload ubuntu26              # застосувати зміни конфігурації
vagrant destroy -f ubuntu26

# Підключення до SSH-машини
vagrant ssh ubuntu26
ssh ubuntu26                         # через ~/.ssh/config.d/
vagrant ssh-config ubuntu26
ssh test1                            # з одного Linux-гостя на інший, див. network.md

# Оновити блок hosts у гості (інстанс, якого немає в команді up)
vagrant provision --provision-with boxlab-hosts ubuntu26-test1

# Підключення до WinRM-машини
vagrant powershell win11
vagrant winrm-config win11

# Box
vagrant box list
vagrant box remove <box.name>
vagrant box prune
```

**Після зміни `machines/<os>/machine.json`** — `vagrant reload <name>`. Це стосується полів `hostname`, `guest`, `communicator`, `cpus`, `memory`, `synced_folder`, `ssh_config_export`, `autostart`, `primary`, `network.ip`, `ssh.private_key_path`, `ssh.insert_key` і `box.resources.*`.

**Після зміни `ssh.username`, `winrm.username` або `winrm.password`** потрібна перезбірка. `vagrant reload` підхопить нове значення лише на боці клієнта Vagrant; обліковку в гостьовій системі створює сценарій автоінсталяції під час інсталяції (`http/*` у SSH-машин, `Autounattend.xml` у Windows), тому в самій VM вона лишиться старою:

```powershell
vagrant destroy -f <name>
.\build.ps1
vagrant up <name>
```

**Після зміни `box.name`** потрібен box, зареєстрований під новим іменем: `.\build.ps1`.

**Після зміни `machines/<os>/<os>.pkr.hcl` або `machines/<os>/http/*`** потрібна повна перезбірка:

```powershell
vagrant destroy -f <name>
.\build.ps1
vagrant up <name>
```

## Далі

- [Опис машини `machine.json`](machine-json.md)
- [Запуск машин](machines.md)
- [Мережа `boxlab`](network.md)
- [SSH-конфіг для IDE](ssh.md)
- [Стенд Windows 11](windows.md)
