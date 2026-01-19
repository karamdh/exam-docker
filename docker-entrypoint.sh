#!/bin/bash
set -e

: "${DB_NAME:=wordpress}"
: "${DB_USER:=wpuser}"
: "${DB_PASSWORD:=wppass}"
: "${DB_ROOT_PASSWORD:=rootpass}"
: "${AUTOINDEX:=on}"
: "${ENABLE_SSL:=0}"

# Conf nginx depuis template
sed "s/__AUTOINDEX__/${AUTOINDEX}/g" /etc/nginx/conf.d/site.conf.template > /etc/nginx/conf.d/site.conf

# ----------------------------
# MySQL: init datadir si besoin + démarrage mysqld
# ----------------------------
mkdir -p /var/lib/mysql /run/mysqld
chown -R mysql:mysql /var/lib/mysql /run/mysqld

# Si pas initialisé (dossier mysql absent), init "insecure" (root sans mdp au début)
if [ ! -d /var/lib/mysql/mysql ]; then
  echo "[entrypoint] Initializing MySQL datadir..."
  mysqld --initialize-insecure --user=mysql --datadir=/var/lib/mysql
fi

# Lancer mysqld en background
echo "[entrypoint] Starting mysqld..."
/usr/sbin/mysqld --user=mysql --datadir=/var/lib/mysql --socket=/run/mysqld/mysqld.sock &
MYSQL_PID=$!

# Attendre qu'il réponde
for i in $(seq 1 60); do
  mysqladmin ping -uroot --socket=/run/mysqld/mysqld.sock >/dev/null 2>&1 && break
  sleep 1
done

if ! mysqladmin ping -uroot --socket=/run/mysqld/mysqld.sock >/dev/null 2>&1; then
  echo "ERROR: MySQL is not responding."
  exit 1
fi

# Root password (si déjà set, ignore)
mysql -uroot --socket=/run/mysqld/mysqld.sock -e "ALTER USER 'root'@'localhost' IDENTIFIED BY '${DB_ROOT_PASSWORD}'; FLUSH PRIVILEGES;" \
  >/dev/null 2>&1 || true

# DB + user + droits
mysql -uroot -p"${DB_ROOT_PASSWORD}" --socket=/run/mysqld/mysqld.sock <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`;
CREATE USER IF NOT EXISTS '${DB_USER}'@'%' IDENTIFIED WITH mysql_native_password BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'%';
FLUSH PRIVILEGES;
SQL

# ----------------------------
# WordPress (download si absent)
# ----------------------------
if [ ! -f /var/www/html/wp-config-sample.php ]; then
  rm -rf /var/www/html/*
  curl -L -o /tmp/wp.tar.gz https://wordpress.org/latest.tar.gz
  tar -xzf /tmp/wp.tar.gz -C /tmp
  mv /tmp/wordpress/* /var/www/html/
  rm -rf /tmp/wp.tar.gz /tmp/wordpress
  chown -R www-data:www-data /var/www/html
fi

if [ ! -f /var/www/html/wp-config.php ]; then
  cp /var/www/html/wp-config-sample.php /var/www/html/wp-config.php
fi

sed -i "s/database_name_here/${DB_NAME}/" /var/www/html/wp-config.php
sed -i "s/username_here/${DB_USER}/" /var/www/html/wp-config.php
sed -i "s/password_here/${DB_PASSWORD}/" /var/www/html/wp-config.php
sed -i "s/define( *'DB_HOST' *, *'[^']*' *);/define('DB_HOST', '127.0.0.1');/" /var/www/html/wp-config.php || true
chown -R www-data:www-data /var/www/html

# ----------------------------
# phpMyAdmin (download)
# ----------------------------
if [ ! -d /usr/share/phpmyadmin ]; then
  mkdir -p /usr/share/phpmyadmin
  curl -L -o /tmp/pma.zip https://files.phpmyadmin.net/phpMyAdmin/5.2.1/phpMyAdmin-5.2.1-all-languages.zip
  unzip -q /tmp/pma.zip -d /tmp
  mv /tmp/phpMyAdmin-*-all-languages/* /usr/share/phpmyadmin/
  rm -rf /tmp/pma.zip /tmp/phpMyAdmin-*-all-languages
  chown -R www-data:www-data /usr/share/phpmyadmin
fi

if [ ! -f /usr/share/phpmyadmin/config.inc.php ]; then
cat > /usr/share/phpmyadmin/config.inc.php <<EOF
<?php
\$cfg['blowfish_secret'] = '1234567890abcdef1234567890abcdef';
\$i = 1;
\$cfg['Servers'][\$i]['auth_type'] = 'cookie';
\$cfg['Servers'][\$i]['host'] = '127.0.0.1';
EOF
chown www-data:www-data /usr/share/phpmyadmin/config.inc.php
fi

# IMPORTANT: ne pas tuer mysqld, il doit rester vivant
# Supervisord lancera nginx + php-fpm, et mysqld tourne déjà.
exec "$@"
