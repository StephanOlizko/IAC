# Counter

[Counter после установки](http://192.168.124.11:30080/)

```text
ThinkBook -> iac-worker1 или iac-worker2, TCP 30080
                                 |
                          Traefik (DaemonSet)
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
