# Kubernetes на KVM

[Схема Excalidraw и управление ВМ](ARCHITECTURE.md)

Учебный стенд на Fedora Server или Workstation с libvirt. Все команды запускаются из k8s_project на основном ноутбуке. Terraform управляет libvirt через SSH, Ansible подключается к ВМ через ProxyJump.

## Управление ВМ

```bash
cd terraform
terraform state list
terraform plan
# Чтобы применить изменения, выполни terraform apply
cd ..
```

Адреса и ресурсы ВМ меняй в [ansible/inventory.yml](../ansible/inventory.yml). Terraform и Ansible читают этот файл напрямую. Порядок добавления и удаления воркеров описан в [ARCHITECTURE.md](ARCHITECTURE.md).

## Вход в готовый кластер

На основном ноутбуке настроены SSH-алиасы iac-cp, iac-worker1 и iac-worker2. На другой машине при наличии ключа и доступа к Lenovo можно использовать `ssh -J ideapad -i .local/node -o UserKnownHostsFile=.local/known_hosts developer@192.168.124.10`.

```bash
ssh developer@iac-cp
kubectl get nodes -o wide
kubectl get pods
docker ps
```

Команда exit вернет в локальный терминал. Отдельные команды можно передавать сразу.

```bash
ssh admin@iac-cp kubectl get pods -A -o wide
ssh developer@iac-worker1 kubectl auth can-i create deployments
ssh developer@iac-worker2 docker version
```

admin имеет cluster-admin. developer может читать список нод и менять ресурсы в namespace counter через роль edit. Этот namespace выбран в их kubeconfig по умолчанию. У обоих отдельные клиентские сертификаты. По требованию курса оба входят в группу docker на всех ВМ. Это дает фактический root на ВМ, включая control plane. Такое разделение ролей подходит только для доверенного учебного стенда.

[Counter](http://192.168.1.100:8080/) запущен в namespace counter. [Схема, API и rolling update](../app/README.md). У каждого worker свой локальный Docker, поэтому образы собираются на каждом воркере.

## Архитектура

| ВМ | IP | vCPU | RAM | Диск |
|---|---|---|---|---|
| iac-cp | 192.168.124.10 | 2 | 3 ГиБ | 32 ГиБ |
| iac-worker1 | 192.168.124.11 | 2 | 3 ГиБ | 32 ГиБ |
| iac-worker2 | 192.168.124.12 | 2 | 3 ГиБ | 32 ГиБ |

Все ВМ используют Ubuntu 24.04 и диски qcow2 с общей базой. Сеть iac-lab использует NAT и резервирование DHCP. Порты на роутере открывать не требуется. Два worker позволяют проверить распределение реплик. Единственный control plane и общий физический хост остаются точками отказа.

## Развертывание с нуля

Нужны Linux x86_64, Terraform (проверено с 1.5.7), Ansible Core 2.18, Python 3, OpenSSH и genisoimage. На гипервизоре нужны Fedora x86_64, KVM и SSH. Алиас ideapad должен подключаться к выделенному хосту под root по ключу. До запуска проверь, что имя указывает на нужную машину и подсети 192.168.124.0/24, 10.244.0.0/16 и 10.96.0.0/12 свободны.

```bash
ssh ideapad 'hostname; ls -l /dev/kvm'
ansible-playbook ansible/prepare.yml
terraform -chdir=terraform init -lockfile=readonly
terraform -chdir=terraform plan
terraform -chdir=terraform apply
ansible-playbook ansible/site.yml
```

- [prepare.yml](../ansible/prepare.yml) ставит пакеты, проверяет SHA256 базового образа Ubuntu и создает пул iac-base. Для установки провайдера используется локальный доступ к Terraform Registry. Не изменяй базовый образ, пока от него зависят диски ВМ.
- Terraform и state находятся на основном ноутбуке. Состояние хранится в `terraform/terraform.tfstate`. Сохрани резервную копию вне Git. На IdeaPad playbook prepare.yml устанавливает [модуль SELinux](../ansible/files/iac_libvirt.cil) для прямого подключения провайдера к libvirt по SSH.
- Проверь группы через `ansible-inventory --graph`. Группа hypervisor содержит Lenovo. Для команд на ВМ используй группу cluster, например `ansible cluster -m ping`.
- nodes.yml обновляет Ubuntu, устанавливает Docker, cri-dockerd и пакеты Kubernetes. cluster.yml настраивает ядро, пользователей, kubeadm init, Flannel и kubeadm join. access.yml проверяет готовность, назначает права и тестирует доступ. app.yml разворачивает Counter и публикует его через HAProxy на IdeaPad.
- Приватный SSH-ключ .local/node остается на управляющей машине. Сохрани его отдельно. Для новой рабочей копии восстанови ключ и .pub до запуска prepare.yml. При пересоздании ВМ проверь новый ключ хоста перед обновлением .local/known_hosts.
- Срок действия клиентских сертификатов ограничен. Повторный запуск playbook сохраняет выданные сертификаты. Для изменения версии Kubernetes нужен отдельный процесс обновления kubeadm.

## Проверка для защиты

```bash
terraform -chdir=terraform plan
ssh ideapad 'virsh list --all; virsh net-dhcp-leases iac-lab'
ssh admin@iac-cp kubectl get nodes -o wide
ssh admin@iac-cp kubectl get pods -A -o wide
ssh developer@iac-worker1 'id; docker ps; kubectl get nodes'
ssh admin@iac-worker2 'id; docker ps; kubectl get nodes'
ansible-playbook ansible/site.yml
```

В выводе get nodes ожидаются три Ready с docker в столбце CONTAINER-RUNTIME. В counter работают пять подов приложения, в ingress-system два пода Traefik. Для отчета нужны скриншоты и отдельная версия инфраструктуры после развертывания приложения. Физический стенд локальный, соответствие формулировке про облако стоит согласовать с преподавателем.

## Хост Lenovo

- Вход по ключу с основного ноутбука через ssh ideapad. Веб-консоль Cockpit на порту 9090, раздел Virtual Machines.
- Включены multi-user.target, автозапуск ВМ и штатное завершение гостевых систем через libvirt-guests. Для разового запуска GNOME выполни на хосте sudo systemctl start graphical.target. Для постоянного возврата графической загрузки используй sudo systemctl set-default graphical.target.
- Закрытие крышки игнорируется даже на батарее. Перед переноской в сумке выключай ноутбук. Настройки находятся в /etc/systemd/logind.conf.d/70-ideapad.conf.
- Сохранение заряда включено через /etc/tmpfiles.d/ideapad-battery.conf. Энергосбережение Wi-Fi отключено для домашнего профиля.

Эти настройки питания и рабочего стола специфичны для ноутбука и не применяются через prepare.yml к другим хостам.