# Kubernetes на KVM

Учебный стенд на Fedora Server или Workstation с libvirt. Все команды запускаются из k8s_project на основном ноутбуке. Terraform работает на гипервизоре, Ansible подключается к ВМ по SSH через него.

## Вход в готовый кластер

```bash
./node cp developer
kubectl get nodes -o wide
kubectl get pods
docker ps
```

Команда exit вернет в локальный терминал. Отдельные команды можно передавать сразу.

```bash
./node cp admin kubectl get pods -A -o wide
./node worker1 developer kubectl auth can-i create deployments
./node worker2 developer docker version
```

admin имеет cluster-admin. developer может читать список нод и менять ресурсы в default через роль edit. У обоих отдельные клиентские сертификаты. По требованию курса оба входят в группу docker на всех ВМ. Это дает фактический root на ВМ, включая control plane. Такое разделение ролей подходит только для доверенного учебного стенда.

Приложения пока нет. При работе с образами учитывай, что у каждого worker свой локальный Docker. Образ, собранный на cp, сам по себе на worker не появится.

## Архитектура

| ВМ | IP | vCPU | RAM | Диск |
|---|---|---|---|---|
| iac-cp | 192.168.124.10 | 2 | 3 ГиБ | 32 ГиБ |
| iac-worker1 | 192.168.124.11 | 2 | 3 ГиБ | 32 ГиБ |
| iac-worker2 | 192.168.124.12 | 2 | 3 ГиБ | 32 ГиБ |

Все ВМ используют Ubuntu 24.04 и диски qcow2 с общей базой. Сеть iac-lab использует NAT и резервирование DHCP. Порты на роутере открывать не требуется. Два worker позволяют проверить распределение реплик. Единственный control plane и общий физический хост остаются точками отказа.

## Развертывание с нуля

Нужны Linux x86_64, Terraform (проверено с 1.5.7), Ansible Core 2.18, Python 3, OpenSSH и tar. На гипервизоре нужны Fedora x86_64, KVM и SSH. Алиас ideapad должен подключаться к выделенному хосту под root по ключу. До запуска проверь, что имя указывает на нужную машину и подсети 192.168.124.0/24, 10.244.0.0/16 и 10.96.0.0/12 свободны.

```bash
ssh ideapad 'hostname; ls -l /dev/kvm'
./prepare
./tf plan
./tf apply
./inventory
ansible-playbook ansible/site.yml
```

- prepare ставит пакеты, проверяет SHA256 базового образа Ubuntu и создает пул iac-base. Для установки провайдера используется локальный доступ к Terraform Registry. Не изменяй базовый образ, пока от него зависят диски ВМ.
- tf отправляет main.tf, lock-файл и открытый ключ на хост и запускает Terraform в /root/iac/terraform. Там же хранится terraform.tfstate. Не запускай apply локально. Храни резервную копию состояния вне Git.
- inventory создает .local/inventory из Terraform output. Файл нужно обновить после изменения адресов или состава машин.
- nodes.yml обновляет Ubuntu, устанавливает Docker, cri-dockerd и пакеты Kubernetes. cluster.yml настраивает ядро, пользователей, kubeadm init, Flannel и kubeadm join. access.yml проверяет готовность, назначает права и тестирует доступ.
- Приватный SSH-ключ .local/node остается на управляющей машине. Сохрани его отдельно. Для новой рабочей копии восстанови ключ и .pub до запуска tf. При пересоздании ВМ проверь новый ключ хоста перед обновлением .local/known_hosts.
- Срок действия клиентских сертификатов ограничен. Повторный запуск playbook сохраняет выданные сертификаты. Для изменения версии Kubernetes нужен отдельный процесс обновления kubeadm.

## Проверка для защиты

```bash
./tf plan
ssh ideapad 'virsh list --all; virsh net-dhcp-leases iac-lab'
./node cp admin kubectl get nodes -o wide
./node cp admin kubectl get pods -A -o wide
./node worker1 developer 'id; docker ps; kubectl get nodes'
./node worker2 admin 'id; docker ps; kubectl get nodes'
ansible-playbook ansible/site.yml
```

В выводе get nodes ожидаются три Ready с docker в столбце CONTAINER-RUNTIME. В default пока нет приложения. Для отчета нужны скриншоты и отдельная версия инфраструктуры после развертывания приложения. Физический стенд локальный, соответствие формулировке про облако стоит согласовать с преподавателем.

## Хост Lenovo

- Вход по ключу с основного ноутбука через ssh ideapad. Веб-консоль Cockpit на порту 9090, раздел Virtual Machines.
- Включены multi-user.target, автозапуск ВМ и штатное завершение гостевых систем через libvirt-guests. Для разового запуска GNOME выполни на хосте sudo systemctl start graphical.target. Для постоянного возврата графической загрузки используй sudo systemctl set-default graphical.target.
- Закрытие крышки игнорируется даже на батарее. Перед переноской в сумке выключай ноутбук. Настройки находятся в /etc/systemd/logind.conf.d/70-ideapad.conf.
- Сохранение заряда включено через /etc/tmpfiles.d/ideapad-battery.conf. Энергосбережение Wi-Fi отключено для домашнего профиля.

Эти настройки питания и рабочего стола специфичны для ноутбука и не применяются скриптом prepare к другим хостам.
