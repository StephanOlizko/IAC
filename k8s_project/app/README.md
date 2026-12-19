# Counter

[Работающий стенд](http://192.168.1.100:8080/)

```text
HAProxy на IdeaPad 192.168.1.100:8080
    |
    +-- iac-worker1:30080 --+
    +-- iac-worker2:30080 --+-- Traefik (DaemonSet, ingress-system)
                                 |
                              Ingress counter
                                 |
                  /api ----------+---------- /
                   |                         |
            backend:5000              frontend:80
            2 x FastAPI               2 x Nginx
                   |
               db:3306
               MySQL (StatefulSet, PV на iac-worker1)
```

Все приложение живет в namespace counter. Манифесты лежат в [k8s/app](../k8s/app), общая инфраструктура (Traefik и хранилище) в [k8s/infra](../k8s/infra).

## API

- GET /api/health проверяет, что процесс жив. Используется в livenessProbe.
- GET /api/ready проверяет доступ к MySQL. Используется в readinessProbe.
- GET /api/counter возвращает значение, POST /api/counter увеличивает его на 1. Ответ содержит value, version и instance, по ним видно, какая реплика и версия ответила.

Этот контракт не меняется, поэтому backend можно переписать на другом языке и выкатить как новую версию.

## Развертывание

```bash
ansible-playbook ansible/app.yml
```

[app.yml](../ansible/app.yml) копирует исходники на воркеры и собирает там образы, применяет k8s/infra, один раз генерирует Secret с паролями БД, применяет k8s/app через kustomize и настраивает HAProxy. Образы локальные, поэтому в манифестах imagePullPolicy: Never.

## Rolling update

Поменяй код и тег backend в [kustomization.yaml](../k8s/app/kustomization.yaml), например на v2. В отдельном терминале наблюдай за подами.

```bash
ssh admin@iac-cp kubectl -n counter get pods -w
ansible-playbook ansible/app.yml
ssh admin@iac-cp kubectl -n counter rollout history deployment/counter-backend
```

Обновляй страницу: version сменится, значение счетчика сохранится. Для отката верни прежний тег и запусти playbook снова.
