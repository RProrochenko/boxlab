require "json"
require "fileutils"

# --- Паралельний up для VirtualBox ---
# Vagrant умів це завжди: у команди `up` --parallel навіть типово увімкнений.
# Але batch_action відкочується на послідовний режим, якщо провайдер сам не
# оголосив підтримку паралелізму — з вбудованих це робить тільки docker,
# VirtualBox ні. Прапорець лежить в options-хеші, який провайдер зареєстрував
# у плагін-менеджері, тож перевизначаємо його тут, до Vagrant.configure.
#
# Типово увімкнено. Вимкнути:
#   vagrant up --no-parallel ...   на одну команду (штатний прапорець Vagrant)
#   VB_PARALLEL=0                  для всіх команд у сесії
#
# `vagrant destroy` лишається послідовним: у нього власний типовий режим
# без паралелізму, і вмикається він лише явним --parallel.
unless ENV["VB_PARALLEL"].to_s.match?(/\A(0|false|no|off)\z/i)
  Vagrant.plugin("2").manager.providers[:virtualbox][1][:parallel] = true
end

# --- Експорт ssh-config для IDE (VS Code Remote-SSH, JetBrains тощо) ---
# Після up/reload/resume кожна машина записує власний файл
# ~/.ssh/config.d/vagrant-<ім'я-машини>, а після destroy — видаляє його.
# Головний ~/.ssh/config має підхоплювати їх рядком "Include config.d/*".
SSH_CONFIG_HOME   = File.expand_path(File.join("~", ".ssh"))
SSH_CONFIG_DIR    = File.join(SSH_CONFIG_HOME, "config.d")
SSH_CONFIG_PREFIX = "vagrant-".freeze

def ssh_config_entry_path(machine_name)
  File.join(SSH_CONFIG_DIR, "#{SSH_CONFIG_PREFIX}#{machine_name}")
end

# Windows-збірка OpenSSH не розуміє "/dev/null".
def ssh_null_device
  Vagrant::Util::Platform.windows? ? "NUL" : "/dev/null"
end

# У ssh_config шлях завжди через "/", інакше Windows-бекслеші читаються як escape.
def ssh_config_quote(path)
  %("#{path.to_s.gsub(File::ALT_SEPARATOR || File::SEPARATOR, '/')}")
end

def warn_missing_ssh_include(ui)
  main_config = File.join(SSH_CONFIG_HOME, "config")
  return if File.exist?(main_config) && File.read(main_config).match?(/^\s*Include\s+.*config\.d/i)

  ui.warn("ssh-config: додайте рядок \"Include config.d/*\" на початок #{main_config}, " \
          "інакше IDE не побачить згенеровані записи")
end

def write_ssh_config_entry(machine)
  info = machine.ssh_info
  if info.nil?
    machine.ui.warn("ssh-config: дані SSH ще недоступні — запис пропущено")
    return
  end

  keys = Array(info[:private_key_path])
  # Окрім імені машини, запис відповідає її hostname в мережі boxlab: ssh test1.
  aliases = [machine.name.to_s, machine.config.vm.hostname].compact.uniq
  lines = ["# Згенеровано Vagrant-тригером. Правки будуть перезаписані.",
           "Host #{aliases.join(' ')}",
           "  HostName #{info[:host]}",
           "  Port #{info[:port]}",
           "  User #{info[:username]}"]
  keys.each { |key| lines << "  IdentityFile #{ssh_config_quote(key)}" }
  lines << "  IdentitiesOnly yes" unless keys.empty?
  lines << "  ForwardAgent #{info[:forward_agent] ? 'yes' : 'no'}"
  # VM перестворюються на тих самих портах, тому known_hosts тільки шкодить.
  lines << "  StrictHostKeyChecking no"
  lines << "  UserKnownHostsFile #{ssh_null_device}"
  lines << "  LogLevel ERROR"

  path = ssh_config_entry_path(machine.name)
  FileUtils.mkdir_p(SSH_CONFIG_DIR)
  File.write(path, lines.join("\n") + "\n")
  machine.ui.info("ssh-config: #{path} → ssh #{machine.name}")
  warn_missing_ssh_include(machine.ui)
rescue SystemCallError => error
  machine.ui.warn("ssh-config: не вдалося записати запис: #{error.message}")
end

def remove_ssh_config_entry(machine)
  path = ssh_config_entry_path(machine.name)
  return unless File.exist?(path)

  File.delete(path)
  machine.ui.info("ssh-config: видалено #{path}")
rescue SystemCallError => error
  machine.ui.warn("ssh-config: не вдалося видалити #{path}: #{error.message}")
end

# --- Спільна мережа boxlab ---
# Крім NAT-адаптера Vagrant, кожна VM отримує другий адаптер у host-only мережі
# 172.16.56.0/24 зі статичною адресою. Адреси видає реєстр .vagrant/boxlab-ips.json:
#   "<ім'я машини>": { "ip": "...", "hostname": "...", "at": <unix-час> }
# Реєстр — єдине джерело записів hosts у Linux-гостях. Самого списку машин для
# цього замало: динамічний інстанс "<base>-<суфікс>" Vagrantfile бачить лише тоді,
# коли його ім'я є в аргументах команди, а реєстр пам'ятає й ті, що вже працюють.
# Файл hosts на Windows (ні на хості, ні в гостя win11) не змінюється.
BOXLAB_ROOT          = __dir__
BOXLAB_SUBNET        = "172.16.56".freeze
BOXLAB_NETMASK       = "255.255.255.0".freeze
BOXLAB_POOL          = (10..250).freeze
BOXLAB_REGISTRY      = File.join(BOXLAB_ROOT, ".vagrant", "boxlab-ips.json")
BOXLAB_STALE_SECONDS = 3600
BOXLAB_KEY_UPLOAD    = "/tmp/boxlab-key".freeze

# Адреса другого адаптера. Інтерфейс — перший фізичний (з /sys/class/net/*/device),
# що не несе default route: так docker0 та veth* не потрапляють під вибір.
# Скрипт працює під /bin/sh (dash в Ubuntu), тому без bash-специфіки.
BOXLAB_NETWORK_SCRIPT = <<~'SH'.freeze
  set -eu
  DEFAULT_IF=$(ip -o -4 route show to default | awk '{print $5; exit}')
  IFACE=
  for path in /sys/class/net/*; do
    name=${path##*/}
    [ -e "$path/device" ] || continue
    [ "$name" = "$DEFAULT_IF" ] && continue
    IFACE=$name
    break
  done
  if [ -z "$IFACE" ]; then
    echo "boxlab: second network adapter not found, run vagrant reload" >&2
    exit 0
  fi
  MAC=$(cat "/sys/class/net/$IFACE/address")

  if command -v netplan >/dev/null 2>&1; then
    FILE=/etc/netplan/60-boxlab.yaml
    NEW=$(mktemp)
    cat > "$NEW" <<YAML
  network:
    version: 2
    ethernets:
      boxlab:
        match:
          macaddress: $MAC
        addresses: [$IP/24]
  YAML
    if ! cmp -s "$NEW" "$FILE"; then
      install -m 600 "$NEW" "$FILE"
      netplan apply
    fi
    rm -f "$NEW"
  else
    if nmcli -t -f NAME connection show | grep -qx boxlab; then
      nmcli connection modify boxlab connection.interface-name "$IFACE" \
        ipv4.method manual ipv4.addresses "$IP/24" ipv6.method disabled
    else
      nmcli connection add type ethernet ifname "$IFACE" con-name boxlab \
        connection.autoconnect yes connection.autoconnect-priority 100 \
        ipv4.method manual ipv4.addresses "$IP/24" ipv6.method disabled
    fi
    ip -4 -o addr show dev "$IFACE" | grep -q " $IP/" || nmcli connection up boxlab
  fi
SH

# Спільний ключ ssh/private-key кладеться в гостя файлом ~/.ssh/boxlab (його вже
# завантажив file-провіжн), а ~/.ssh/config вказує ssh-клієнту гостя використовувати
# його для всіх хостів. VM перестворюються на тих самих адресах, тому known_hosts
# вимкнено.
BOXLAB_KEY_SCRIPT = <<~'SH'.freeze
  set -eu
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  sed 's/\r$//' /tmp/boxlab-key > "$HOME/.ssh/boxlab"
  chmod 600 "$HOME/.ssh/boxlab"
  rm -f /tmp/boxlab-key
  CONFIG="$HOME/.ssh/config"
  touch "$CONFIG"
  sed -i '/^# BEGIN boxlab$/,/^# END boxlab$/d' "$CONFIG"
  cat >> "$CONFIG" <<'EOF'
  # BEGIN boxlab
  Host *
    IdentityFile ~/.ssh/boxlab
    IdentitiesOnly yes
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
    LogLevel ERROR
  # END boxlab
  EOF
  chmod 600 "$CONFIG"
  if command -v restorecon >/dev/null 2>&1; then restorecon -R "$HOME/.ssh"; fi
SH

# Блок "IP  hostname" у /etc/hosts між маркерами; решту файлу скрипт не чіпає.
# Рядок 127.0.1.1 прибирається: його додає Vagrant/Ubuntu, і через нього власне
# ім'я машини вказувало б на loopback замість адреси boxlab.
BOXLAB_HOSTS_SCRIPT = <<~'SH'.freeze
  set -eu
  NEW=$(mktemp)
  sed -e '/^# BEGIN boxlab$/,/^# END boxlab$/d' -e '/^127\.0\.1\.1[[:space:]]/d' /etc/hosts > "$NEW"
  printf '# BEGIN boxlab\n%s\n# END boxlab\n' "$HOSTS_BLOCK" >> "$NEW"
  if ! cmp -s "$NEW" /etc/hosts; then
    cat "$NEW" > /etc/hosts
  fi
  rm -f "$NEW"
SH

# Windows-гість: адреса приходить від Vagrant, тут лише дозвіл на ping із мережі
# boxlab. Нова мережа в Windows спершу вважається Public, тому профіль — Any.
# Файл hosts гостя не змінюється.
BOXLAB_WINDOWS_SCRIPT = <<~'PS'.freeze
  if (-not (Get-NetFirewallRule -Name 'boxlab-icmp-in' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name 'boxlab-icmp-in' -DisplayName 'boxlab: ICMPv4 echo' `
      -Protocol ICMPv4 -IcmpType 8 -Direction Inbound -Action Allow -Profile Any | Out-Null
  }
PS

def boxlab_machine_created?(name)
  File.exist?(File.join(BOXLAB_ROOT, ".vagrant", "machines", name.to_s, "virtualbox", "id"))
end

def boxlab_registry_read
  registry = JSON.parse(File.read(BOXLAB_REGISTRY))
  abort "boxlab: #{BOXLAB_REGISTRY} must contain a JSON mapping" unless registry.is_a?(Hash)
  registry.select { |_name, entry| entry.is_a?(Hash) && entry["ip"].is_a?(String) && entry["hostname"].is_a?(String) }
rescue Errno::ENOENT
  {}
rescue JSON::ParserError, SystemCallError => error
  abort "boxlab: #{BOXLAB_REGISTRY}: #{error.message}"
end

def boxlab_registry_write(registry)
  FileUtils.mkdir_p(File.dirname(BOXLAB_REGISTRY))
  tmp = "#{BOXLAB_REGISTRY}.#{Process.pid}.tmp"
  File.write(tmp, JSON.pretty_generate(registry) + "\n")
  File.rename(tmp, BOXLAB_REGISTRY)
end

def boxlab_registry_forget(name)
  registry = boxlab_registry_read
  boxlab_registry_write(registry) if registry.delete(name.to_s)
end

# Видає адреси машинам із wanted, прибирає застарілі записи, пише реєстр, якщо він
# змінився. Запис без створеної VM і без звернення в цій команді вважається застарілим
# через BOXLAB_STALE_SECONDS: так не лишаються адреси від перерваних `vagrant up`.
def boxlab_allocate(registry, resolved, wanted)
  before = JSON.generate(registry)
  now = Time.now.to_i
  registry.delete_if do |name, entry|
    !wanted.include?(name) && !boxlab_machine_created?(name) && now - entry["at"].to_i > BOXLAB_STALE_SECONDS
  end
  reserved = resolved.values.map { |_, options, _, _| options["network_ip"] }.compact

  wanted.each do |name|
    _profile, options, hostname, _communicator = resolved.fetch(name)
    desired = options["network_ip"]
    entry = registry[name]

    # Hostname або адресу займає лише запис живої машини; запис неіснуючої звільняється.
    registry.select { |other, e| other != name && e["hostname"].casecmp?(hostname) }.each_key do |other|
      abort "#{name}: hostname #{hostname} is already used by machine #{other} (#{BOXLAB_REGISTRY})" if boxlab_machine_created?(other)
      registry.delete(other)
    end

    if desired
      holder, = registry.find { |other, e| other != name && e["ip"] == desired }
      if holder
        abort "#{name}: network.ip #{desired} is already used by machine #{holder} (#{BOXLAB_REGISTRY})" if boxlab_machine_created?(holder)
        registry.delete(holder)
      end
      ip = desired
    elsif entry && !reserved.include?(entry["ip"])
      ip = entry["ip"]
    else
      taken = registry.reject { |other, _| other == name }.values.map { |e| e["ip"] } + reserved
      ip = BOXLAB_POOL.map { |octet| "#{BOXLAB_SUBNET}.#{octet}" }.find { |candidate| !taken.include?(candidate) }
      abort "#{name}: no free address left in #{BOXLAB_SUBNET}.0/24" unless ip
    end

    next if entry && entry["ip"] == ip && entry["hostname"] == hostname

    registry[name] = { "ip" => ip, "hostname" => hostname, "at" => now }
  end

  boxlab_registry_write(registry) if JSON.generate(registry) != before
  registry
end

def boxlab_hosts_script(registry)
  block = registry.values
                  .select { |e| e["ip"].match?(/\A\d{1,3}(\.\d{1,3}){3}\z/) && e["hostname"].match?(/\A[a-zA-Z0-9-]+\z/) }
                  .sort_by { |e| e["ip"].split(".").map(&:to_i) }
                  .map { |e| "#{e['ip']}  #{e['hostname']}" }
                  .join("\n")
  "HOSTS_BLOCK='#{block}'\n#{BOXLAB_HOSTS_SCRIPT}"
end

# Нова або видалена машина змінює реєстр, а запущені гості тримають старий блок.
# Оновлюємо тих, що визначені в цьому Vagrantfile, працюють і не названі в команді
# (названі отримають актуальний блок власним провіжном). Інстанси, яких немає в
# аргументах, Vagrantfile не бачить: їм потрібен
#   vagrant provision --provision-with boxlab-hosts <ім'я>
def boxlab_refresh_hosts(env, resolved, skip)
  registry = boxlab_registry_read
  script = boxlab_hosts_script(registry)
  resolved.each do |name, (_profile, _options, _hostname, communicator)|
    next unless communicator == "ssh" && registry.key?(name) && !skip.include?(name) && !ARGV.include?(name)

    begin
      other = env.machine(name.to_sym, :virtualbox)
      other.communicate.sudo(script, error_check: false) if other.state.id == :running
    rescue StandardError => error
      env.ui.warn("boxlab: не вдалося оновити hosts на #{name}: #{error.message}")
    end
  end
end

def read_json(path, label)
  config = JSON.parse(File.read(path))
  abort "#{label}: expected a non-empty JSON mapping" unless config.is_a?(Hash) && !config.empty?
  config
rescue JSON::ParserError, SystemCallError => error
  abort "#{label}: #{error.message}"
end

# --- Динамічне налаштування розгортання: власна назва інстансу ---
# Приклад:
#   vagrant up ubuntu26-name_test
#
# Жодних змінних середовища задавати не треба: Vagrantfile сам шукає серед
# аргументів поточної команди (ARGV) токен виду "<базова-назва>-<суфікс>"
# і на льоту реєструє окрему, повністю ізольовану машину з таким іменем на
# базі профілю "<базова-назва>". Працює однаково для up/ssh/halt/destroy/status.
def custom_suffixes_for(base_name)
  pattern = /\A#{Regexp.escape(base_name)}-([a-zA-Z0-9][a-zA-Z0-9_-]*)\z/
  ARGV.each_with_object([]) do |arg, found|
    match = pattern.match(arg)
    found << match[1] if match && !found.include?(match[1])
  end
end

machine_paths = Dir.glob(File.join(__dir__, "machines", "*", "machine.json")).sort
abort "machines: no VM configuration files found" if machine_paths.empty?

resolved = {}
hostnames = []
network_ips = []

machine_paths.each do |path|
  label = "machines/#{File.basename(File.dirname(path))}/machine.json"
  settings = read_json(path, label)
  unknown = settings.keys - %w[os name hostname guest communicator winrm cpus memory autostart primary synced_folder ssh_config_export ssh network box]
  abort "#{label}: unknown settings: #{unknown.join(', ')}" unless unknown.empty?

  os_name = settings["os"]
  unless os_name.is_a?(String) && os_name.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/)
    abort "#{label}: os must be a valid OS-template name"
  end

  base_name = settings["name"]
  unless base_name.is_a?(String) && base_name.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/)
    abort "#{label}: name must contain only letters, digits, hyphens and underscores"
  end
  abort "Duplicate machine name: #{base_name}" if resolved.key?(base_name)

  box = settings["box"]
  abort "#{label}: box must be a non-empty mapping" unless box.is_a?(Hash) && !box.empty?
  unknown = box.keys - %w[name resources]
  abort "#{base_name}: unknown box settings: #{unknown.join(', ')}" unless unknown.empty?
  abort "#{base_name}: box must specify name" unless box["name"].is_a?(String) && !box["name"].strip.empty?

  hostname = settings.fetch("hostname", base_name)
  unless hostname.is_a?(String) && hostname.match?(/\A[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\z/)
    abort "#{base_name}: hostname must be 1-63 letters, digits or internal hyphens"
  end
  abort "Duplicate hostname: #{hostname}" if hostnames.include?(hostname.downcase)
  hostnames << hostname.downcase

  box_resources = box.fetch("resources", {})
  unless box_resources.is_a?(Hash) && (box_resources.keys - %w[cpus memory]).empty?
    abort "#{base_name}: resources may contain only cpus and memory"
  end
  options = { "cpus" => 2, "memory" => 2048, "autostart" => false, "ssh_config_export" => true,
              "primary" => false, "synced_folder" => true }
            .merge(box_resources).merge(settings.slice("cpus", "memory", "autostart", "primary", "synced_folder", "ssh_config_export"))
  %w[cpus memory].each do |key|
    abort "#{base_name}: #{key} must be a positive integer" unless options[key].is_a?(Integer) && options[key].positive?
  end
  %w[autostart primary synced_folder ssh_config_export].each do |key|
    abort "#{base_name}: #{key} must be true or false" unless [true, false].include?(options[key])
  end

  communicator = settings.fetch("communicator", "ssh")
  abort "#{base_name}: communicator must be ssh or winrm" unless %w[ssh winrm].include?(communicator)
  ssh = settings.fetch("ssh", {})
  if communicator == "ssh"
    abort "#{base_name}: ssh must be a non-empty mapping" unless ssh.is_a?(Hash) && !ssh.empty?
    allowed = %w[username private_key_path public_key_path insert_key]
    abort "#{base_name}: unsupported ssh settings" unless (ssh.keys - allowed).empty?
    abort "#{base_name}: ssh.username must be a non-empty string" unless ssh["username"].is_a?(String) && !ssh["username"].strip.empty?
    %w[private_key_path public_key_path].each do |key|
      abort "#{base_name}: ssh.#{key} must be a non-empty string" unless ssh[key].is_a?(String) && !ssh[key].strip.empty?
    end
    if ssh.key?("insert_key") && ![true, false].include?(ssh["insert_key"])
      abort "#{base_name}: ssh.insert_key must be true or false"
    end
  elsif settings.key?("ssh")
    abort "#{base_name}: ssh settings conflict with #{communicator} communicator"
  end
  winrm = settings["winrm"]
  if winrm
    abort "#{base_name}: winrm must be a mapping" unless winrm.is_a?(Hash)
    abort "#{base_name}: winrm settings conflict with #{communicator}" unless communicator == "winrm"
  end
  guest = settings["guest"]
  if guest == "windows" && hostname.length > 15
    abort "#{base_name}: Windows hostname must be at most 15 characters"
  end

  network = settings.fetch("network", {})
  abort "#{base_name}: network must be a mapping" unless network.is_a?(Hash)
  abort "#{base_name}: unsupported network settings" unless (network.keys - %w[ip]).empty?
  if network.key?("ip")
    network_ip = network["ip"]
    octet = network_ip.to_s[/\A#{Regexp.escape(BOXLAB_SUBNET)}\.(\d{1,3})\z/, 1]
    unless octet && (2..254).cover?(octet.to_i) && network_ip == "#{BOXLAB_SUBNET}.#{octet.to_i}"
      abort "#{base_name}: network.ip must be an address from #{BOXLAB_SUBNET}.2 to #{BOXLAB_SUBNET}.254"
    end
    abort "Duplicate network.ip: #{network_ip}" if network_ips.include?(network_ip)
    network_ips << network_ip
    options["network_ip"] = network_ip
  end

  vagrant_profile = { "box" => box["name"], "ssh" => ssh }
  vagrant_profile["guest"] = guest if guest
  vagrant_profile["winrm"] = winrm if winrm
  resolved[base_name] = [vagrant_profile, options, hostname, communicator]

  # --- Кастомні інстанси "<base_name>-<суфікс>", якщо такий токен є серед ARGV ---
  custom_suffixes_for(base_name).each do |suffix|
    custom_name = "#{base_name}-#{suffix}"
    abort "Duplicate machine name: #{custom_name}" if resolved.key?(custom_name)

    # Hostname кастомного інстансу — це сам суфікс (а не базовий hostname + суфікс).
    # "_" у ньому не дозволений за DNS-правилами, тому замінюється на "-".
    custom_hostname = suffix.tr('_', '-')
    unless custom_hostname.match?(/\A[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\z/)
      abort "#{custom_name}: hostname must be 1-63 letters, digits or internal hyphens"
    end
    abort "Duplicate hostname: #{custom_hostname}" if hostnames.include?(custom_hostname.downcase)
    hostnames << custom_hostname.downcase
    if guest == "windows" && custom_hostname.length > 15
      abort "#{custom_name}: Windows hostname must be at most 15 characters"
    end

    # Кастомний інстанс ніколи не претендує на primary — primary лишається за базовою машиною.
    # Фіксована network.ip належить базовій машині, інстанс бере адресу з реєстру.
    custom_options = options.merge("primary" => false, "network_ip" => nil)
    resolved[custom_name] = [vagrant_profile, custom_options, custom_hostname, communicator]
  end
end

abort "Only one machine may be primary" if resolved.values.count { |_, options, _, _| options["primary"] } > 1

# --- Адреси boxlab ---
# Видаються лише командам, що (пере)запускають машину; решта читає реєстр як є.
# Машина без запису в реєстрі отримує мережу при першому up/reload/provision.
boxlab = boxlab_registry_read
boxlab_command = ARGV.find { |arg| !arg.start_with?("-") }
if %w[up reload resume provision].include?(boxlab_command)
  named = resolved.keys & ARGV
  wanted =
    if !named.empty?
      named
    elsif boxlab_command == "up"
      # `vagrant up` без імен піднімає autostart-машини, а якщо їх немає — усі.
      autostart = resolved.keys.select { |name| resolved[name][1]["autostart"] }
      autostart.empty? ? resolved.keys : autostart
    else
      resolved.keys.select { |name| boxlab_machine_created?(name) }
    end
  boxlab = boxlab_allocate(boxlab, resolved, wanted)
end
boxlab_hosts = boxlab_hosts_script(boxlab)

Vagrant.configure("2") do |config|
  resolved.each do |name, (profile, options, hostname, communicator)|
    config.vm.define name, primary: options["primary"], autostart: options["autostart"] do |vm|
      vm.vm.box = profile["box"]
      vm.vm.box_version = profile["box_version"] if profile.key?("box_version")
      vm.vm.hostname = hostname
      vm.vm.guest = profile["guest"].to_sym if profile.key?("guest")
      vm.vm.communicator = communicator
      vm.vm.synced_folder ".", "/vagrant", disabled: true unless options["synced_folder"]

      if communicator == "ssh"
        ssh = profile.fetch("ssh", {})
        vm.ssh.username = ssh["username"] if ssh.key?("username")
        vm.ssh.insert_key = ssh["insert_key"] if ssh.key?("insert_key")
        vm.ssh.private_key_path = File.expand_path(ssh["private_key_path"], __dir__) if ssh.key?("private_key_path")
      elsif profile.fetch("winrm", {}).key?("username")
        vm.winrm.username = profile["winrm"]["username"]
      end

      # --- Мережа boxlab: другий адаптер зі статичною адресою з реєстру ---
      if (entry = boxlab[name])
        # Linux: адресу ставить власний провіжн (guest "linux" Vagrant мережу не вміє,
        # а netplan Ubuntu він налаштовує ненадійно). Windows: auto_config Vagrant.
        vm.vm.network "private_network", ip: entry["ip"], netmask: BOXLAB_NETMASK,
                                         auto_config: communicator == "winrm"

        if communicator == "ssh"
          ssh = profile.fetch("ssh", {})
          vm.vm.provision "boxlab-network", type: "shell", run: "always", privileged: true,
                                            inline: "IP=#{entry['ip']}\n#{BOXLAB_NETWORK_SCRIPT}"
          vm.vm.provision "boxlab-key-file", type: "file", run: "always",
                                             source: File.expand_path(ssh["private_key_path"], __dir__),
                                             destination: BOXLAB_KEY_UPLOAD
          vm.vm.provision "boxlab-key", type: "shell", run: "always", privileged: false,
                                        inline: BOXLAB_KEY_SCRIPT
          vm.vm.provision "boxlab-hosts", type: "shell", run: "always", privileged: true,
                                          inline: boxlab_hosts

          # Новий або знищений інстанс змінює реєстр: оновити hosts на працюючих машинах.
          vm.trigger.after [:up, :reload, :resume] do |t|
            t.name = "Refresh boxlab hosts on running machines"
            t.ruby { |env, machine| boxlab_refresh_hosts(env, resolved, [machine.name.to_s]) }
          end
        else
          vm.vm.provision "boxlab-windows", type: "shell", run: "always", inline: BOXLAB_WINDOWS_SCRIPT
        end
      end

      vm.trigger.after :destroy do |t|
        t.name = "Release boxlab address"
        # destroy без підтвердження скасовується — тоді машина ще жива, запис лишаємо.
        t.ruby do |env, machine|
          if machine.state.id == :not_created
            boxlab_registry_forget(machine.name)
            boxlab_refresh_hosts(env, resolved, [machine.name.to_s])
          end
        end
      end

      # --- Тригери: тримати ~/.ssh/config.d/vagrant-<name> в актуальному стані ---
      if communicator == "ssh" && options["ssh_config_export"]
        vm.trigger.after [:up, :reload, :resume] do |t|
          t.name = "Update SSH config for VS Code"
          t.ruby { |_env, machine| write_ssh_config_entry(machine) }
        end

        vm.trigger.after :destroy do |t|
          t.name = "Remove SSH config for VS Code"
          # destroy без підтвердження скасовується — тоді машина ще жива, запис лишаємо.
          t.ruby { |_env, machine| remove_ssh_config_entry(machine) if machine.state.id == :not_created }
        end
      end

      vm.vm.provider "virtualbox" do |vb|
        vb.name = name
        vb.memory = options["memory"]
        vb.cpus = options["cpus"]
      end
    end
  end
end
