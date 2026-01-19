FROM debian:buster
ENV DEBIAN_FRONTEND=noninteractive

# Fix repos buster (archived)
RUN sed -i 's|http://deb.debian.org/debian|http://archive.debian.org/debian|g' /etc/apt/sources.list \
 && sed -i 's|http://security.debian.org/debian-security|http://archive.debian.org/debian-security|g' /etc/apt/sources.list \
 && sed -i '/buster-updates/d' /etc/apt/sources.list \
 && echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99no-check-valid

# Base packages
RUN apt-get update && apt-get install -y \
    nginx \
    php-fpm php-mysql php-mbstring php-xml php-gd php-curl php-zip php-json \
    wget curl unzip ca-certificates openssl gnupg lsb-release \
    supervisor dos2unix \
 && rm -rf /var/lib/apt/lists/*

# MySQL repo key B7B3B788A8D3785C -> keyring (signed-by) -> install mysql-server
RUN apt-get update && apt-get install -y ca-certificates curl gnupg dirmngr \
 && mkdir -p /usr/share/keyrings \
 && gpg --keyserver keyserver.ubuntu.com --recv-keys B7B3B788A8D3785C \
 && gpg --export B7B3B788A8D3785C | gpg --dearmor -o /usr/share/keyrings/mysql-archive.gpg \
 && gpg --batch --yes --delete-keys B7B3B788A8D3785C \
 && echo "deb [signed-by=/usr/share/keyrings/mysql-archive.gpg] http://repo.mysql.com/apt/debian buster mysql-8.0" > /etc/apt/sources.list.d/mysql.list \
 && apt-get update \
 && apt-get install -y mysql-server \
 && rm -rf /var/lib/apt/lists/*


COPY supervisord.conf /etc/supervisor/conf.d/supervisord.conf
COPY nginx/nginx.conf /etc/nginx/nginx.conf
COPY nginx/site.conf.template /etc/nginx/conf.d/site.conf.template

COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN dos2unix /usr/local/bin/docker-entrypoint.sh && chmod +x /usr/local/bin/docker-entrypoint.sh

RUN mkdir -p /run/php /var/www/html /etc/nginx/ssl

EXPOSE 80 443
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["/usr/bin/supervisord","-n"]
