[← README](../README.md)

# Мережа `boxlab`

Кожна машина, яку піднімають командами `up`, `reload`, `resume` або `provision`, отримує другий мережевий адаптер у host-only мережі `172.16.56.0/24` зі статичною адресою. Перший адаптер лишається NAT: через нього працюють `vagrant ssh` і вихід в інтернет.

Образи Packer і box'и для цього не змінюються.

## Адреси

Адреси видає реєстр `.vagrant/boxlab-ips.json` (каталог `.vagrant/` лежить у `.gitignore`):

```json
{
  "ubuntu26-test1": { "ip": "172.16.56.10", "hostname": "test1", "at": 1790871100 }
}
```

- Адреса береться з діапазону `172.16.56.10`–`172.16.56.250`: найменша вільна.
- Запис створюється при першому `up`, `reload`, `resume` або `provision` машини і далі зберігається, доки не зміниться hostname або `network.ip` машини.
- `vagrant destroy` видаляє запис. Запис машини, якої не існує і до якої не звертались понад годину, видаляється при наступному `up`, `reload`, `resume` або `provision`.
- `network.ip` у `machines/<os>/machine.json` задає адресу вручну: від `172.16.56.2` до `172.16.56.254`, унікальну. Для динамічних інстансів (`<name>-<суфікс>`) поле ігнорується, вони беруть адресу з реєстру. Опис поля — [Опис машини `machine.json`](machine-json.md).
- Якщо hostname уже зайнятий створеною машиною з реєстру, Vagrant зупиняється з повідомленням `hostname … is already used by machine …`.

Перший `up` створює на хості Host-Only адаптер VirtualBox для цієї підмережі.

## Записи hosts у гостях

У Linux-гостях (`ubuntu26`, `rocky10` та їхні інстанси) `/etc/hosts` містить блок із усіма машинами реєстру, включно з `win11`:

```
# BEGIN boxlab
172.16.56.10  test1
172.16.56.11  ubuntu-dev
172.16.56.12  win11
# END boxlab
```

- Ім'я в записі — hostname гостя, а не ім'я машини Vagrant: `test1`, а не `ubuntu26-test1`.
- Рядки поза маркерами скрипт не змінює, окрім `127.0.1.1 …`, який він видаляє.
- Провіжн `boxlab-hosts` виконується при кожному запуску машини.
- `up`, `reload` і `resume` SSH-машини, а також `destroy` будь-якої машини оновлюють блок у працюючих SSH-машинах, які визначені в `Vagrantfile` і не названі в команді.
- `up`, `reload` і `resume` машини `win11` блок в інших гостях не оновлюють: запис про `win11` з'являється в Linux-гості лише після наступного виконання в ньому провіжну `boxlab-hosts`.
- Динамічні інстанси, яких немає в аргументах команди, `Vagrantfile` не бачить.

  В обох випадках блок оновлюють вручну:

  ```powershell
  vagrant provision --provision-with boxlab-hosts ubuntu26-test1
  ```

Файл hosts на Windows (на хості й у гості `win11`) не змінюється. `win11` резолвить інші машини лише за IP.

## Налаштування адреси

| Гість | Як ставиться адреса |
|---|---|
| Ubuntu | Провіжн `boxlab-network` пише `/etc/netplan/60-boxlab.yaml` (відповідність за MAC-адресою) і виконує `netplan apply` |
| Rocky | Провіжн `boxlab-network` створює підключення `boxlab` через `nmcli` |
| Windows 11 | Vagrant (`auto_config`); провіжн `boxlab-windows` додає правило брандмауера `boxlab-icmp-in` для вхідного ICMPv4 echo в усіх профілях |

Для Linux обирається перший фізичний інтерфейс (з каталогом `device` у `/sys/class/net/<ім'я>/`), який не несе default route. Якщо другого адаптера немає, провіжн виводить повідомлення `second network adapter not found` і завершується без помилки; адаптер з'являється після `vagrant reload`.

## Ключ для з'єднань між машинами

Провіжни `boxlab-key-file` і `boxlab-key` кладуть `ssh/private-key` у гостя як `~/.ssh/boxlab` (права `600`; на Rocky додатково `restorecon`) і дописують у `~/.ssh/config` блок:

```
# BEGIN boxlab
Host *
  IdentityFile ~/.ssh/boxlab
  IdentitiesOnly yes
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
# END boxlab
```

Публічний ключ уже лежить в `authorized_keys` кожного Linux-образу. Тому з однієї Linux-машини на іншу підключаються без пароля:

```bash
ssh test1
ssh user@172.16.56.11
```

Ключ потрапляє в гостя при `up`, а не в `.box`.

## Хто кого бачить

| Звідки | Куди | Як |
|---|---|---|
| Linux-гість | Linux-гість, `win11` | за hostname або IP; між Linux-гостями ще й за ключем |
| Хост | Linux-гість | `ssh test1` ([SSH-конфіг для IDE](ssh.md)) або за IP |
| Хост | `win11` | `vagrant powershell win11` або за IP |
| `win11` | будь-яка машина | за IP |

## Машини, створені до появи мережі

Адреса видається при першому `up`, `reload`, `resume` або `provision`. Адаптер додається при перезапуску VM, тому для вже створених машин:

```powershell
vagrant reload ubuntu26
```

## Далі

- [Запуск машин](machines.md)
- [SSH-конфіг для IDE](ssh.md)
- [Опис машини `machine.json`](machine-json.md)
