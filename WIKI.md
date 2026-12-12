# Документация по вызовам методов меню из консоли

## Запуск и справка для всех команд

Все команды выполняются от имени `root`. Справку по параметрам любой команды можно вывести через `--help` или `-h`.

## Создать сайт
Вызов со всеми параметрами для полноценного сайта
```bash
/root/vm_menu/bash_scripts/actions/create_site.sh \
  --domain example.com --mode full --db_name db_example --db_user usr_example \
  --db_password 'example-password' --php_version 8.4 \
  --is_ssl Y --is_ssl_www Y --ssl_email admin@example.com --is_redirect_to_https Y
```
Вызов с минимальным набором параметров для полноценного сайта
```bash
/root/vm_menu/bash_scripts/actions/create_site.sh \
  --domain example.com --mode full --db_name db_example --db_user usr_example \
  --db_password 'example-password'
```
Вызов со всеми параметрами для сайта на симлинках
```bash
/root/vm_menu/bash_scripts/actions/create_site.sh \
  --domain linked.example.com --mode link --path_site_from_links /var/www/html/bx-site \
  --php_version 8.4 --is_ssl Y --is_ssl_www Y \
  --ssl_email admin@example.com --is_redirect_to_https Y
```
Вызов с минимальным набором параметров для сайта на симлинках
```bash
/root/vm_menu/bash_scripts/actions/create_site.sh \
  --domain linked.example.com --mode link --path_site_from_links /var/www/html/bx-site
```
Описание параметров
| Параметр | Описание | Обязательность | По умолчанию | Пример |
|----------|----------|:--------------:|:------------:|--------|
| domain | Домен сайта | Да | - | example.com |
| mode | Режим создания сайта (full - полноценный сайт, link - сайт на симлинках)| Да (только full или link) | - | full или link |
| db_name | Название базы данных | Да (если mode full) | - | db_test |
| db_user | Пользователь базы данных | Да (если mode full) | - | user_test |
| db_password | Пароль базы данных | Да (если mode full) | - | 12345 |
| path_site_from_links | Полный путь к сайту (для создание символических ссылок на bitrix, upload, images, local) | Да (если mode link) | - | /var/www/html/bx-site |
| php_version | Версия PHP-FPM для сайта | Нет | Из настроек меню (обычно 8.4) | 8.4 |
| is_ssl | Выпуск SSL Let`s Encrypt сертификата | Нет | N | Y или N |
| is_ssl_www | Выпускать SSL сертификат для WWW | Нет | `BS_LETS_ENCRYPT_WWW` (N) | Y или N |
| ssl_email | Email для Let`s Encrypt сертификата | Нет | admin@domain - где domain домен сайта (admin@example.com) | admin@example.com |
| is_redirect_to_https | Редирект с HTTP на HTTPS при выпуске сертификата (`is_ssl=Y`) | Нет | `BS_REDIRECT_TO_HTTPS` (Y) | Y или N |

## Показать список сайтов

Вызов без параметров
```bash
/root/vm_menu/bash_scripts/actions/list_sites.sh
```

## Выпустить сертификат Let's Encrypt

Вызов со всеми параметрами
```bash
/root/vm_menu/bash_scripts/actions/get_lets_encrypt_certificate.sh \
  --domain example.com --path_site /var/www/html/example.com \
  --is_www Y --email admin@example.com --is_redirect_to_https Y
```

Вызов с минимальным набором параметров для сайта по умолчанию
```bash
/root/vm_menu/bash_scripts/actions/get_lets_encrypt_certificate.sh --domain example.com
```

| Параметр | Описание | Обязательность | По умолчанию |
|----------|----------|:--------------:|:------------:|
| domain | Домен для сертификата | Да | — |
| path_site | Абсолютный путь к корню сайта | Нет | Путь сайта по умолчанию из настроек |
| is_www | Включить в сертификат `www.<domain>` | Нет | `BS_LETS_ENCRYPT_WWW` (N) |
| email | Email для Let's Encrypt | Нет | `admin@<domain>` |
| is_redirect_to_https | Включить редирект на HTTPS | Нет | `BS_REDIRECT_TO_HTTPS` (Y) |

## Включить или отключить редирект HTTP → HTTPS

Вызов со всеми параметрами
```bash
/root/vm_menu/bash_scripts/actions/enable_or_disable_redirect_http_to_https.sh \
  --site example.com --action enable
```

Вызов с минимальным набором параметров для сайта по умолчанию
```bash
/root/vm_menu/bash_scripts/actions/enable_or_disable_redirect_http_to_https.sh --action disable
```

`action` — `enable` или `disable`. `site` — имя каталога сайта, например `example.com` или `bx-site`. Повторный вызов оставляет выбранное состояние.

## Включить или отключить эмуляцию BitrixVM

Вызов со всеми параметрами (он же минимальный)
```bash
/root/vm_menu/bash_scripts/actions/emulate_bitrix_vm.sh --action enable
```

Для отключения передайте `--action disable`. Повторный вызов оставляет выбранное состояние.

## Изменить версию PHP сайта

Вызов со всеми параметрами
```bash
/root/vm_menu/bash_scripts/actions/change_php_version.sh --site example.com --php_version 8.4
```

Вызов с минимальным набором параметров для сайта по умолчанию
```bash
/root/vm_menu/bash_scripts/actions/change_php_version.sh --php_version 8.4
```

## Настроить SMTP

Вызов со всеми параметрами
```bash
/root/vm_menu/bash_scripts/actions/settings_smtp_sites.sh \
  --site example.com --email_from noreply@example.com --host smtp.example.com --port 465 \
  --is_auth Y --login noreply@example.com --password 'example-password' \
  --authentication_method plain --enable_tls Y
```

Вызов с минимальным набором параметров для сайта по умолчанию
```bash
/root/vm_menu/bash_scripts/actions/settings_smtp_sites.sh \
  --email_from noreply@example.com --host smtp.example.com --password 'example-password'
```

| Параметр | Описание | Обязательность | По умолчанию |
|----------|----------|:--------------:|:------------:|
| site | Имя каталога сайта | Нет | Сайт по умолчанию |
| email_from | Адрес отправителя | Да | — |
| host | Адрес SMTP-сервера | Да | — |
| port | Порт SMTP-сервера | Нет | 465 |
| is_auth | Использовать SMTP-аутентификацию (`Y` или `N`) | Нет | Y |
| login | Логин SMTP | Нет | Значение `email_from` |
| password | Пароль SMTP | Да, если `is_auth=Y` | — |
| authentication_method | Метод SMTP-аутентификации | Нет | auto |
| enable_tls | Использовать TLS (`Y` или `N`) | Нет | Y |

## Установить или удалить Sphinx

Вызов для установки
```bash
/root/vm_menu/bash_scripts/actions/install_or_delete_sphinx.sh --action install
```

Вызов для удаления
```bash
/root/vm_menu/bash_scripts/actions/install_or_delete_sphinx.sh --action delete --yes
```

## Установить или удалить Netdata

Вызов для установки
```bash
/root/vm_menu/bash_scripts/actions/install_or_delete_netdata.sh --action install
```

Вызов для удаления
```bash
/root/vm_menu/bash_scripts/actions/install_or_delete_netdata.sh --action delete --yes
```

После установки команда выведет адрес панели, логин и пароль.

## Установить или удалить сервер конвертации файлов

Локальный сервер конвертации доступен только в редакции **«1С-Битрикс24: Энтерпрайз»**. [Требования Битрикс24](https://dev.1c-bitrix.ru/learning/course/index.php?COURSE_ID=48&LESSON_ID=21876).

В интерактивном меню редакция выбранного портала проверяется сразу после подтверждения установки (`Y`). При запуске через CLI проверка выполняется автоматически. Если редакция другая, в сообщении об ошибке появится её название. Если определить редакцию не удалось, установка также остановится. В обоих случаях Ansible не запускается и пакеты не устанавливаются.

При удалении сервера конвертации редакция не проверяется.

Вызов со всеми параметрами для установки
```bash
/root/vm_menu/bash_scripts/actions/install_or_delete_file_conversion_server.sh \
  --action install --domain example.com --full_path_site /var/www/html/example.com
```

Вызов с минимальным набором параметров для сайта по умолчанию
```bash
/root/vm_menu/bash_scripts/actions/install_or_delete_file_conversion_server.sh \
  --action install --domain example.com
```

Вызов для удаления
```bash
/root/vm_menu/bash_scripts/actions/install_or_delete_file_conversion_server.sh --action delete --yes
```

## Удалить сайт

Вызов со всеми параметрами (он же минимальный)
```bash
/root/vm_menu/bash_scripts/actions/delete_site.sh --site example.com --yes
```

`site` — имя каталога сайта. У полного сайта удаляются также его БД и пользователь БД. При удалении сайта на симлинках сохраняются общие файлы и БД.

## Обновить пакеты сервера

Вызов без параметров
```bash
/root/vm_menu/bash_scripts/actions/update_server.sh
```

При изменении конфигурационных файлов пакетами команда выбирает действие по умолчанию, а если пакет требует выбора — сохраняет текущий файл.

## Обновить меню

Вызов без параметров
```bash
/root/vm_menu/bash_scripts/actions/update_menu.sh
```

Канал обновлений определяется по установленным ОС и версии меню.

## Перезагрузить сервер

Вызов со всеми параметрами (он же минимальный)
```bash
/root/vm_menu/bash_scripts/actions/reboot_server.sh --yes
```

## Выключить сервер

Вызов со всеми параметрами (он же минимальный)
```bash
/root/vm_menu/bash_scripts/actions/power_off_server.sh --yes
```

## Прямой вызов через cli.sh

Файлы в `actions/` — обёртки. Они передают имя команды в `/root/vm_menu/bash_scripts/cli.sh`. Параметры, значения по умолчанию и `--yes` те же, что в разделах выше. Все команды выполняются от имени `root`.

Справка со списком команд
```bash
/root/vm_menu/bash_scripts/cli.sh --help
```
или
```bash
/root/vm_menu/bash_scripts/cli.sh -h
```

Версия меню
```bash
/root/vm_menu/bash_scripts/cli.sh --version
```
или
```bash
/root/vm_menu/bash_scripts/cli.sh -v
```

Справка по одной команде
```bash
/root/vm_menu/bash_scripts/cli.sh create_site --help
```
или
```bash
/root/vm_menu/bash_scripts/cli.sh create_site -h
```

Вызов со всеми параметрами для полноценного сайта
```bash
/root/vm_menu/bash_scripts/cli.sh create_site \
  --domain example.com --mode full --db_name db_example --db_user usr_example \
  --db_password 'example-password' --php_version 8.4 \
  --is_ssl Y --is_ssl_www Y --ssl_email admin@example.com --is_redirect_to_https Y
```

Вызов с минимальным набором параметров для полноценного сайта
```bash
/root/vm_menu/bash_scripts/cli.sh create_site \
  --domain example.com --mode full --db_name db_example --db_user usr_example \
  --db_password 'example-password'
```

Имена команд: `list_sites`, `create_site`, `get_lets_encrypt_certificate`, `enable_or_disable_redirect_http_to_https`, `emulate_bitrix_vm`, `change_php_version`, `settings_smtp_sites`, `install_or_delete_sphinx`, `install_or_delete_netdata`, `install_or_delete_file_conversion_server`, `delete_site`, `update_server`, `update_menu`, `reboot_server`, `power_off_server`.

Примеры остальных команд
```bash
/root/vm_menu/bash_scripts/cli.sh list_sites
/root/vm_menu/bash_scripts/cli.sh get_lets_encrypt_certificate --domain example.com
/root/vm_menu/bash_scripts/cli.sh emulate_bitrix_vm --action enable
/root/vm_menu/bash_scripts/cli.sh change_php_version --php_version 8.4
/root/vm_menu/bash_scripts/cli.sh settings_smtp_sites \
  --email_from noreply@example.com --host smtp.example.com --password 'example-password'
/root/vm_menu/bash_scripts/cli.sh install_or_delete_sphinx --action install
/root/vm_menu/bash_scripts/cli.sh install_or_delete_sphinx --action delete --yes
/root/vm_menu/bash_scripts/cli.sh delete_site --site example.com --yes
/root/vm_menu/bash_scripts/cli.sh update_server
/root/vm_menu/bash_scripts/cli.sh reboot_server --yes
```
