[← README](../README.md)

# Збірка box

## Через `build.ps1`

```powershell
.\build.ps1
```

Скрипт послідовно:

1. Обходить `machines/*/machine.json` і показує нумерований список машин. Каталог без `machine.json` (напр. `_skeleton`) пропускається.
2. Перевіряє, що обраний `machine.json` містить `os`, `name` і `box`, а `box.name` відповідає `^[a-zA-Z0-9][a-zA-Z0-9._-]*$`.
3. Якщо в каталозі машини є `http/Autounattend.xml` — підставляє в нього `${hostname}`, `${username}` і `${admin_password}` з `machine.json` і пакує результат в окремий ISO засобами IMAPI2. Для машин без цього файлу крок пропускається. Подробиці — [Стенд Windows 11](windows.md).
4. `packer init machines/<os>` — встановлює плагіни, закріплені в шаблоні.
5. `packer validate machines/<os>` — перевіряє шаблон.
6. `packer build -force machines/<os>` — збирає образ.
7. Перевіряє, що box-файл з іменем `box.name` створено.
8. Якщо ISO з кроку 3 створювався — видаляє його.
9. `vagrant box add --name <box.name> <box-файл> --force` — реєструє box у Vagrant.

Vagrant шукає box за іменем у власному індексі, тому без кроку 9 `vagrant up` звертається до Vagrant Cloud.

Якщо `vagrant` не знайдено в `PATH`, скрипт завершується помилкою після збірки box; текст помилки містить команду для ручної реєстрації.

Якщо в корені репозиторію лежить `packer.exe`, скрипт викликає саме його; інакше — `packer` з `PATH`.

## Вручну

```powershell
packer init machines/<os>
packer validate machines/<os>
packer build -force machines/<os>
```

Кожен каталог `machines/<os>/` — самостійна конфігурація Packer із власним блоком `required_plugins`. Каталог `machines/` цілком конфігурацією не є, тому `packer build machines` не спрацює.

Ручний режим не виконує крок 3, тому машина з `http/Autounattend.xml` збирається тільки через `build.ps1`.

## Далі

- [Опис машини `machine.json`](machine-json.md)
- [Стенд Windows 11](windows.md)
- [Додати нову ОС](add-os.md)
- [Запуск машин](machines.md)
