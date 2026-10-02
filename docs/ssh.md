[← README](../README.md)

# SSH-конфіг для IDE

Кожна SSH-машина після `up`, `reload` і `resume` записує свій запис у `~/.ssh/config.d/vagrant-<ім'я-машини>`, а після `destroy` видаляє його. Запис видаляється лише тоді, коли машина справді перейшла в стан `not_created`. Порт, ключ і користувача Vagrant бере з живої машини.

Один раз додайте на початок `~/.ssh/config`:

```
Include config.d/*
```

Якщо цього рядка немає, `Vagrantfile` виводить попередження після кожного запису.

Далі ім'я машини — звичайний SSH-хост, який бачать VS Code (**Remote Explorer → SSH**), JetBrains Gateway, `scp`, `rsync`:

```powershell
ssh ubuntu26-test1
code --remote ssh-remote+ubuntu26-test1 /home/<username>
```

Запис відповідає і імені машини (`ubuntu26-test1`), і hostname гостя (`test1`), тому працюють обидва варіанти:

```powershell
ssh ubuntu26-test1
ssh test1
```

## Згенерований запис

```
# Згенеровано Vagrant-тригером. Правки будуть перезаписані.
Host ubuntu26-test1 test1
  HostName 127.0.0.1
  Port 2222
  User <username>
  IdentityFile "<шлях-до-проєкту>/ssh/private-key"
  IdentitiesOnly yes
  ForwardAgent no
  StrictHostKeyChecking no
  UserKnownHostsFile NUL
  LogLevel ERROR
```

`IdentitiesOnly yes` додається лише за наявності хоча б одного ключа. `UserKnownHostsFile` на Windows-хості дорівнює `NUL`, на інших — `/dev/null`.

## Ключова пара

`ssh/private-key` і `ssh/private-key.pub` зберігаються в самому репозиторії: у `.gitignore` їх немає, а `.gitattributes` задає для них правила кінців рядків. Приватний ключ доступний кожному, хто має доступ до репозиторію.

Пара спільна для всіх SSH-машин: шаблон Packer кладе `ssh/private-key.pub` у гостьову ОС під час інсталяції (`authorized_key`), а Vagrant підключається за `ssh/private-key` — шлях задає `ssh.private_key_path` у `machines/<os>/machine.json`.

Для з'єднань між машинами `Vagrantfile` при `up` копіює `ssh/private-key` у гостя як `~/.ssh/boxlab` — див. [Мережа `boxlab`](network.md).

## Вимкнути

Для окремої машини — у `machines/<os>/machine.json`:

```json
"ssh_config_export": false
```

Типово `true`. Для `communicator: "winrm"` тригери не реєструються.

## Далі

- [Мережа `boxlab`](network.md)
- [Запуск машин](machines.md)
- [Типові операції](operations.md)
