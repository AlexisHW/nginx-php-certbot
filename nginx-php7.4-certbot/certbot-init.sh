#!/bin/sh
set -e

threshold=30
needs_renewal=false

# Wait for Nginx start
sleep 3

# If domain is not set ("_") or EMAIL is not set — exit
if [ "$DOMAIN" = "_" ] || [ -z "$DOMAIN" ] || [ -z "$EMAIL" ]; then
    echo "[certbot-init] DOMAIN or EMAIL var is not set, auto SSL issue is skipped."
    exit 0
else
    # If script is called directly, and domain is not set in default.conf - replace
    sed -i 's/server_name _;/server_name $DOMAIN;/g' /etc/nginx/http.d/default.conf
fi

FIRST_DOMAIN=$(echo "$DOMAIN" | awk '{print $1}')
CONF_FILE="/etc/nginx/conf.d/default.conf"

if [ ! -d "/etc/letsencrypt/live/$FIRST_DOMAIN" ]; then
    DOMAIN_ARGS=$(echo "$DOMAIN" | sed 's/ / -d /g')
    echo "[certbot-init] Running initial SSL cert issue for: $DOMAIN..."
    certbot certonly --webroot \
        -w /var/www/certbot \
        --non-interactive \
        --agree-tos \
        --email "$EMAIL" \
        -d $DOMAIN_ARGS
else
    echo "[certbot-init] Certificate for $FIRST_DOMAIN exists."

    cert_output=$(certbot certificates 2>/dev/null)
    printf '%s\n' "$cert_output" | while IFS= read -r line; do
        case "$line" in
            *"VALID: "*" days"*)
                temp="${line#*VALID: }"
                days_left="${temp%% days*}"

                if [ "$days_left" -le "$threshold" ]; then
                    echo "Certificate expires in $days_left days (<= $threshold) - needs renewal"
                    certbot renew -n --no-random-sleep-on-renew
                else
                    echo "Certificate valid for $days_left days (> $threshold) - installing"
                    certbot install --cert-name "$FIRST_DOMAIN" --nginx
                fi
                ;;
        esac
    done

    exit $?
fi

# Add ssl support to default.conf if missing
if [ -d "/etc/letsencrypt/live/$FIRST_DOMAIN" ] && ! grep -q "ssl_certificate" "$CONF_FILE"; then
    cat <<EOF > "$CONF_FILE"
server {
    listen 80;
    server_name ${DOMAIN};

    location ^~ /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    location / {
        return 301 https://\$host\$request_uri;
    }
}

server {
    listen 443 ssl;
    server_name ${DOMAIN};
    root /var/www/html;
    index index.php index.html;

    ssl_certificate /etc/letsencrypt/live/${FIRST_DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${FIRST_DOMAIN}/privkey.pem;

    location ~ /\. {
        deny all;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }

    location ~ \.php\$ {
        try_files \$uri =404;
        fastcgi_pass 127.0.0.1:9000;
        fastcgi_index index.php;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
    }
}
EOF
    /usr/sbin/nginx -s reload
    echo "[certbot-init] HTTPS enabled for $DOMAIN."
fi
