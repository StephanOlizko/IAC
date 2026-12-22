# Инфраструктура как код. Kubernetes и Counter

На Lenovo IdeaPad с Fedora и KVM развернут кластер Kubernetes 1.35.12 из трех ВМ Ubuntu 24.04. Приложение Counter хранит общий счетчик в MySQL.

![Схема размещения ВМ и обработки HTTP-запросов](docs/cluster.png)

[Исходник схемы Excalidraw](docs/cluster.excalidraw)

## 1. Подготовка ThinkBook и IdeaPad

Начинаем с Fedora на IdeaPad без виртуальных машин. На ThinkBook нужны Git, SSH, Ansible, Terraform 1.5 или новее, kubectl, OpenSSL и mkisofs или genisoimage. Ключ ~/.ssh/id_ed25519 должен давать доступ к root@ideapad. Для подключения Ansible и Terraform указываем в `~/.ssh/config` адрес из [инвентаря](ansible/inventory/hypervisor.yml).

```sshconfig
Host ideapad
    HostName 192.168.1.100
    User root
    IdentityFile ~/.ssh/id_ed25519
```

[Ansible](ansible/prepare.yml) устанавливает KVM и libvirt на IdeaPad, загружает образ Ubuntu 24.04 и добавляет на ThinkBook маршрут к сети ВМ.

```bash
ansible-playbook -K -l hypervisor,localhost ansible/prepare.yml
```

## 2. Создание трех ВМ

[Terraform](terraform/main.tf) создает сеть, пул хранения и три ВМ. Для каждой ВМ он создает диск, ISO с настройками cloud-init и домен libvirt. Адреса закреплены за MAC в [terraform.tfvars](terraform/terraform.tfvars).

Сначала смотрим план. Затем сохраняем его в plan.tfplan и применяем. Из результата Terraform формируем инвентарь Ansible.

```bash
cd terraform
terraform init
terraform plan
terraform plan -out plan.tfplan
terraform apply plan.tfplan
terraform output -raw inventory > ../ansible/inventory/cluster.yml
cd ..
```

После первого запуска Ubuntu проверяем SSH и Python на всех трех ВМ.

```bash
ansible cluster -m ping
```

![ВМ в libvirt и IP из Terraform](docs/machines.png)

## 3. Установка Kubernetes

На всех ВМ устанавливаем Docker, cri-dockerd и инструменты Kubernetes. Настраиваем сеть и создаем пользователей admin и developer.

```bash
ansible-playbook -l cluster ansible/k8s_setup/nodes.yml
ansible-playbook -l cluster ansible/k8s_setup/runtime.yml
```

На cp запускаем kubeadm init и устанавливаем Flannel для сети подов. Затем подключаем worker1 и worker2 через kubeadm join.

```bash
ansible-playbook -l cluster ansible/k8s_setup/cluster.yml
ansible-playbook -l cluster ansible/k8s_setup/workers.yml
```

Последний плейбук создает namespace counter, назначает [права доступа](ansible/templates/rbac.yml) и копирует конфигурации kubectl на локальную машину. Выбираем admin и проверяем, что все три ноды перешли в Ready.

```bash
ansible-playbook -l cluster,localhost ansible/k8s_setup/access.yml
export KUBECONFIG=./k8s/admin.conf
kubectl get nodes
```

Admin управляет кластером. Developer может создавать Deployment в counter, но не в default.

![Проверка прав admin и developer](docs/access.png)

## 4. Сборка Counter v1

Передаем исходники через SSH в docker build. Образы хранятся локально, поэтому собираем [backend](app/backend/Dockerfile) и [frontend](app/frontend/Dockerfile) на обоих воркерах.

```bash
tar -C app/backend -cf - . | ssh developer@192.168.124.11 docker build --build-arg APP_VERSION=v1 -t counter-backend:v1 -
tar -C app/backend -cf - . | ssh developer@192.168.124.12 docker build --build-arg APP_VERSION=v1 -t counter-backend:v1 -
tar -C app/frontend -cf - . | ssh developer@192.168.124.11 docker build --build-arg APP_VERSION=v1 -t counter-frontend:v1 -
tar -C app/frontend -cf - . | ssh developer@192.168.124.12 docker build --build-arg APP_VERSION=v1 -t counter-frontend:v1 -
```

## 5. Запуск приложения и MySQL

Для первого запуска создаем Secret с паролями приложения и root в namespace counter.

```bash
kubectl create secret generic counter-db \
  --from-literal=DB_PASSWORD="$(openssl rand -hex 24)" \
  --from-literal=MYSQL_ROOT_PASSWORD="$(openssl rand -hex 24)"
```

Запускаем frontend, создаем том на worker1 и разворачиваем MySQL через StatefulSet. При первом запуске MySQL выполняет SQL из ConfigMap. Затем запускаем backend и проверяем ресурсы.

```bash
kubectl apply -f k8s/app/frontend.yml
kubectl apply -f k8s/infra/storage.yml
kubectl apply -f k8s/app/db.yml
kubectl apply -f k8s/app/backend.yml
kubectl get storageclass,pv,pvc,service,deploy,rs,po -o wide
```

У frontend и backend по две реплики. PVC в состоянии Bound связывает MySQL с томом на worker1. Данные сохраняются при пересоздании пода.

![Ноды, поды и том MySQL](docs/nodes.png)

## 6. Публикация через Traefik

Устанавливаем контроллер Traefik и применяем правила Ingress. Запросы к /api идут в backend, остальные во frontend.

```bash
kubectl apply -f k8s/infra/traefik.yml
kubectl apply -f k8s/app/ingress.yml
kubectl get ingress -o wide
curl http://192.168.124.10:30080
```

Открываем [Counter](http://192.168.124.10:30080) в браузере. В v1 нажатие синей кнопки увеличивает счетчик на 1.

## 7. Обновление до v2

Выбираем тег v2.0, чтобы собрать образы из обновленных исходников. Повторяем сборку на обоих воркерах.

```bash
git switch --detach v2.0
tar -C app/backend -cf - . | ssh developer@192.168.124.11 docker build --build-arg APP_VERSION=v2 -t counter-backend:v2 -
tar -C app/backend -cf - . | ssh developer@192.168.124.12 docker build --build-arg APP_VERSION=v2 -t counter-backend:v2 -
tar -C app/frontend -cf - . | ssh developer@192.168.124.11 docker build --build-arg APP_VERSION=v2 -t counter-frontend:v2 -
tar -C app/frontend -cf - . | ssh developer@192.168.124.12 docker build --build-arg APP_VERSION=v2 -t counter-frontend:v2 -
```

Применяем новые версии Deployment. Kubernetes постепенно заменяет поды через RollingUpdate.

```bash
kubectl apply -f k8s/app/backend.yml
kubectl apply -f k8s/app/frontend.yml
kubectl rollout status deployment/counter-backend
kubectl rollout status deployment/counter-frontend
kubectl get rs
```

![ReplicaSet и результат обновления](docs/rollout.png)

## 8. Результат

| v1.0, шаг +1 | v2.0, шаг +2 |
|---|---|
| ![Counter v1](docs/counter-v1.png) | ![Counter v2](docs/counter.png) |

Через NodePort 30080 на обоих воркерах API v2 возвращает одно и то же значение из MySQL.

```bash
curl http://192.168.124.11:30080/api/counter
curl http://192.168.124.12:30080/api/counter
```

![Ingress и ответы API](docs/routing.png)

### Ресурсы ВМ в Terraform

| ВМ | vCPU v1.0 | vCPU v2.0 | Память, МиБ | Диск, ГиБ |
|---|---:|---:|---:|---:|
| cp | 2 | 2 | 2560 | 20 |
| worker1 | 2 | 2 | 3072 | 30 |
| worker2 | 1 | **2** | 2048 | 20 |
| Всего | 5 | **6** | 7680 | 70 |

В `terraform.tfvars` для worker2 изменили `vcpu` с 1 на 2. Terraform пересоздал ВМ с прежним диском.

```bash
cd terraform
terraform plan -out=worker2.tfplan
terraform apply worker2.tfplan
cd ..
```

![План Terraform. Изменение vCPU с 1 до 2 требует замены ВМ](docs/replace.png)

| До terraform apply | После terraform apply |
|---|---|
| [![nproc на worker2 до замены, 1 vCPU](docs/nproc-before.png)](docs/before.png) | [![nproc на worker2 после замены, 2 vCPU](docs/nproc-after.png)](docs/after.png) |
