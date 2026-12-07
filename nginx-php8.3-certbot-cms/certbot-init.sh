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

# Use first domain from the list (equal to Let's Encrypt folder name)
FIRST_DOMAIN=$(echo "$DOMAIN" | awk '{print $1}')

if [ -d "/etc/letsencrypt/live/$FIRST_DOMAIN" ]; then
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

# Set -d flags for all domains
DOMAIN_ARGS=$(echo "$DOMAIN" | sed 's/ / -d /g')

echo "[certbot-init] Running initial SSL cert issue for: $DOMAIN..."
certbot --nginx \
    --non-interactive \
    --agree-tos \
    --redirect \
    --email "$EMAIL" \
    -d $DOMAIN_ARGS
