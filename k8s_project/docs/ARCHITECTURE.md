# Как устроен стенд и как менять состав кластера

![Основной ноутбук, гипервизор Lenovo и три ВМ Kubernetes](cluster.svg)

[Открыть схему в полном размере](cluster.svg) | [Скачать исходник Excalidraw](cluster.excalidraw)

Для редактирования открой файл `cluster.excalidraw` в [Excalidraw](https://excalidraw.com/). После правок экспортируй SVG в `docs/cluster.svg`, чтобы обновить картинку в Markdown.

[Приложение Counter и его публикация](../app/README.md)

## Откуда идут команды

Все примеры запускаются на основном ноутбуке из `k8s_project`. Terraform работает на основном ноутбуке. На Lenovo запущены libvirt и три ВМ. На каждой ВМ свой Docker. Ansible устанавливает Kubernetes через kubeadm, подключает воркеры и настраивает доступ.

- **Через Lenovo.** Ansible использует SSH ProxyJump через `ideapad`. Ему достаточно доступа к Lenovo. Для первого входа на новую ВМ используется пользователь `ubuntu`, которого настраивает cloud-init.
- **Напрямую.** Домашний профиль Wi-Fi направляет пакеты для `192.168.124.0/24` через `192.168.1.100`. Lenovo пересылает их в сеть ВМ. Правила firewalld и nftables разрешают основному ноутбуку по MAC доступ к SSH, Kubernetes API, ping и NodePort (30000-32767 TCP/UDP). Прямой доступ настроен отдельно от Terraform и `prepare.yml`.

```bash
ssh ideapad                         # Гипервизор
ssh iac-worker1                     # ВМ напрямую под developer
ssh -J ideapad developer@iac-worker1 # Та же ВМ через Lenovo
kubectl --context ideapad get nodes # Прямой запрос к 192.168.124.10:6443
ssh admin@iac-cp kubectl get pods -A # SSH с правами admin
```

Локальный контекст `ideapad` использует права `developer`. Для обслуживания узлов ниже используется `admin`. Сеть ВМ и сеть подов различаются. Flannel связывает поды внутри кластера в `10.244.0.0/16`. Прямого маршрута с ноутбука к IP подов нет.

## Один инвентарь для Terraform и Ansible

В [ansible/inventory.yml](../ansible/inventory.yml) группа hypervisor содержит физический Lenovo. В cluster входят control с одним хостом cp и workers с рабочими узлами. Имена ВМ должны быть уникальными в обеих группах.

[Terraform](../terraform/main.tf) читает YAML через `yamldecode` и объединяет хосты control и workers. Из имени хоста получается имя ВМ с префиксом iac-. Поля ansible_host, vcpu и ram_mib задают IP, число процессоров и память в МиБ. После правок сначала проверь план Terraform. Ansible сразу видит новый состав, даже если ВМ еще не созданы.

[prepare.yml](../ansible/prepare.yml) готовит основной ноутбук и гипервизор. [site.yml](../ansible/site.yml) настраивает ВМ кластера, разворачивает приложение и HAProxy на гипервизоре. Для работы с отдельной машиной используй SSH или Ansible.

```bash
ansible-inventory --graph
ansible cluster -m ping
ansible worker1 -m command -a hostname
```

## Где работает Terraform

Из корня проекта используй `terraform -chdir=terraform plan`. Если перейти в каталог конфигурации, команды короче.

```bash
cd terraform
terraform state list
terraform plan
# После проверки плана при необходимости выполни terraform apply
cd ..
```

**Основной ноутбук.** [Провайдер](../terraform/main.tf) подключается напрямую через `qemu+ssh://root@ideapad/system`. Имя ideapad берется из `~/.ssh/config`. Локальные юниты systemd для Terraform не нужны.

**IdeaPad.** [Модуль iac_libvirt](../ansible/files/iac_libvirt.cil) разрешает sshd_session_t обращаться к сокетам типа virt_var_run_t и подключаться к virtproxyd_t. Для проверки процесса клиента virtproxyd_t получает поиск в каталогах и чтение файлов типа sshd_session_t в /proc. Правила действуют для типов SELinux, включая другие SSH-сеансы. SELinux остается в Enforcing. Проверка с основного ноутбука - `ssh ideapad 'getenforce; semodule -l | grep iac_libvirt'`. Для отката выполни `ssh ideapad semodule -r iac_libvirt`. Это может прервать доступ провайдера. Следующий запуск prepare.yml восстановит модуль.

На IdeaPad также работает `iac-lab-access.timer`. Он проверяет правила nftables для прямого доступа с основного ноутбука к ВМ и восстанавливает их после сброса. Это отдельная настройка сети. Terraform и Ansible через ProxyJump от нее не зависят.

Рабочий state находится в `terraform/terraform.tfstate` на основном ноутбуке. Если на существующем стенде план неожиданно предлагает создать все машины, остановись и проверь наличие state и выбранный workspace.

Ключ `.local/node` хранится на основном ноутбуке. Сохрани его вместе с `.pub` и state вне Git. Ключ для SSH на Lenovo и ключ для входа на ВМ разные.

## Создать стенд с нуля

Если три ВМ уже работают, пропусти этот раздел. [Требования к хосту и инструментам](README.md#развертывание-с-нуля).

```bash
ansible-playbook ansible/prepare.yml
terraform -chdir=terraform init -lockfile=readonly
terraform -chdir=terraform plan
terraform -chdir=terraform apply
ansible-playbook ansible/site.yml
ssh admin@iac-cp kubectl get nodes -o wide
```

`plan` показывает изменения. `apply` заново строит план и запрашивает подтверждение. Введи `yes` только после проверки. На пустом стенде ожидается 11 ресурсов. Два общих ресурса (сеть и пул) и по три на каждую ВМ (домен libvirt, диск qcow2, ISO cloud-init). После apply есть машины с Ubuntu. Kubernetes устанавливает [Ansible](../ansible/site.yml).

## Добавить одну ВМ

Пример для временного `worker3`. Сначала проверь запас памяти на Lenovo через `ssh ideapad free -h`. Три текущие ВМ уже получили 9 ГиБ из примерно 13 ГиБ доступной системе памяти. Проверь, что адрес свободен, включая резервации DHCP.

В [инвентаре](../ansible/inventory.yml) добавь блок на одном уровне с worker2 внутри workers.hosts. Сохрани остальные машины.

```yaml
worker3:
  ansible_host: 192.168.124.13
  vcpu: 2
  ram_mib: 2048
```

`for_each = local.nodes` связывает ресурсы с ключом `worker3`. При переименовании ключа Terraform может предложить удалить старую ВМ вместе с диском и создать новую.

```bash
terraform -chdir=terraform plan
# Ожидается 3 to add, 0 to change, 0 to destroy
terraform -chdir=terraform apply
ansible worker3 -m wait_for_connection
ansible worker3 -m command -a hostname
```

Если нужна только ВМ, здесь можно остановиться. Учти, что следующий полный запуск playbook включит ее в кластер. Чтобы добавить воркер сразу, выполни команды ниже.

```bash
ansible-playbook ansible/site.yml
ssh admin@iac-cp kubectl get nodes -o wide
```

Ожидаемый результат для нового узла - `iac-worker3 Ready`. Дождись завершения cloud-init, если SSH еще недоступен. Локальные SSH-алиасы автоматически не создаются. После установки кластера можно войти через `ssh -J ideapad -i .local/node -o UserKnownHostsFile=.local/known_hosts developer@192.168.124.13`.

## Удалить один воркер

Пример относится только к добавленному выше `worker3`. Для ВМ, которую не присоединяли к Kubernetes, пропусти drain и delete node. Для единственного control plane эта процедура не подходит.

1. Проверь, что поды можно перенести, а нужные данные с диска сохранены. Освободи узел и проверь размещение подов.

```bash
ssh admin@iac-cp kubectl drain iac-worker3 --ignore-daemonsets
ssh admin@iac-cp kubectl get pods -A -o wide
```

Если drain заблокирован, разберись с причиной до удаления ВМ. При отмене верни узел в работу через `ssh admin@iac-cp kubectl uncordon iac-worker3`.

2. Удали только блок `worker3` из `workers.hosts` в инвентаре. Проверь, что Terraform удаляет ровно три ресурса с ключом `["worker3"]`. Данные на диске ВМ будут потеряны.

```bash
terraform -chdir=terraform plan
# Ожидается 0 to add, 0 to change, 3 to destroy
terraform -chdir=terraform apply
```

3. После успешного удаления ВМ удали оставшийся объект Node и проверь кластер.

```bash
ssh admin@iac-cp kubectl delete node iac-worker3
ssh admin@iac-cp kubectl get nodes
terraform -chdir=terraform plan
```

При повторном использовании IP проверь новый SSH-ключ ВМ через консоль Cockpit. После сверки удали старую запись из `.local/known_hosts` командой `ssh-keygen -f .local/known_hosts -R 192.168.124.13`.

## Удалить весь стенд

**Команда destroy удаляет все ВМ, их диски, сеть и пул iac-lab.** Для удаления одного воркера используй процедуру выше. Для просмотра полного плана без удаления выполни `terraform -chdir=terraform plan -destroy`.

Только если весь кластер больше не нужен и данные сохранены, выполни `terraform -chdir=terraform destroy` и проверь план перед подтверждением. Fedora, libvirt и базовый образ в iac-base останутся. YAML останется описанием желаемого стенда. Записи в known_hosts и kubeconfig станут неактуальными. После создания нового кластера обнови их, включая сертификаты в локальном kubeconfig.

Справка по [kubectl drain](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_drain/) и [terraform destroy](https://developer.hashicorp.com/terraform/cli/commands/destroy).