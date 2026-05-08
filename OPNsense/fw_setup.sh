#!/bin/sh

KEY="KEY"
SECRET="SECRET"
URL="http://10.10.99.1/api"

api() {
  curl -s -k -u "$KEY:$SECRET" -H "Content-Type: application/json" "$@"
}

echo "Creating RFC1918 alias..."
api -X POST "$URL/firewall/alias/addItem" -d '{
  "alias": {
    "enabled": "1",
    "name": "RFC1918",
    "type": "network",
    "content": "10.0.0.0/8\n172.16.0.0/12\n192.168.0.0/16",
    "description": "Private networks"
  }
}'

echo ""
echo "Creating CP_Ports alias..."
api -X POST "$URL/firewall/alias/addItem" -d '{
  "alias": {
    "enabled": "1",
    "name": "CP_Ports",
    "type": "port",
    "content": "8000\n9000",
    "description": "Captive portal ports"
  }
}'

echo ""
echo "Applying aliases..."
api -X POST "$URL/firewall/alias/reconfigure"

create_restricted_vlan() {
  IFACE="$1"
  ZONE="$2"
  DESC="$3"

  echo ""
  echo "Creating rules for $DESC ($IFACE)..."

  api -X POST "$URL/firewall/filter/addRule" -d "{
    \"rule\": {
      \"enabled\": \"1\",
      \"action\": \"pass\",
      \"interface\": \"$IFACE\",
      \"direction\": \"in\",
      \"ipprotocol\": \"inet\",
      \"protocol\": \"TCP/UDP\",
      \"source_net\": \"$IFACE\",
      \"destination_net\": \"(self)\",
      \"destination_port\": \"53\",
      \"description\": \"$DESC - Allow DNS\"
    }
  }"

  api -X POST "$URL/firewall/filter/addRule" -d "{
    \"rule\": {
      \"enabled\": \"1\",
      \"action\": \"pass\",
      \"interface\": \"$IFACE\",
      \"direction\": \"in\",
      \"ipprotocol\": \"inet\",
      \"protocol\": \"UDP\",
      \"source_net\": \"any\",
      \"destination_net\": \"any\",
      \"destination_port\": \"67-68\",
      \"description\": \"$DESC - Allow DHCP\"
    }
  }"

  api -X POST "$URL/firewall/filter/addRule" -d "{
    \"rule\": {
      \"enabled\": \"1\",
      \"action\": \"pass\",
      \"interface\": \"$IFACE\",
      \"direction\": \"in\",
      \"ipprotocol\": \"inet\",
      \"protocol\": \"TCP\",
      \"source_net\": \"$IFACE\",
      \"destination_net\": \"(self)\",
      \"destination_port\": \"CP_Ports\",
      \"description\": \"$DESC - Allow captive portal\"
    }
  }"

  api -X POST "$URL/firewall/filter/addRule" -d "{
    \"rule\": {
      \"enabled\": \"1\",
      \"action\": \"pass\",
      \"interface\": \"$IFACE\",
      \"direction\": \"in\",
      \"ipprotocol\": \"inet\",
      \"protocol\": \"any\",
      \"source_net\": \"__captiveportal_zone_$ZONE\",
      \"destination_net\": \"RFC1918\",
      \"destination_not\": \"1\",
      \"description\": \"$DESC - Authenticated internet only\"
    }
  }"

  api -X POST "$URL/firewall/filter/addRule" -d "{
    \"rule\": {
      \"enabled\": \"1\",
      \"action\": \"block\",
      \"interface\": \"$IFACE\",
      \"direction\": \"in\",
      \"ipprotocol\": \"inet\",
      \"protocol\": \"any\",
      \"source_net\": \"$IFACE\",
      \"destination_net\": \"any\",
      \"description\": \"$DESC - Block all unauthenticated\"
    }
  }"
}

# Admin VLAN - full access after auth
echo "Creating Admin VLAN10 rules..."

api -X POST "$URL/firewall/filter/addRule" -d '{
  "rule": {
    "enabled": "1",
    "action": "pass",
    "interface": "opt1",
    "direction": "in",
    "ipprotocol": "inet",
    "protocol": "TCP/UDP",
    "source_net": "opt1",
    "destination_net": "(self)",
    "destination_port": "53",
    "description": "Admin VLAN10 - Allow DNS"
  }
}'

api -X POST "$URL/firewall/filter/addRule" -d '{
  "rule": {
    "enabled": "1",
    "action": "pass",
    "interface": "opt1",
    "direction": "in",
    "ipprotocol": "inet",
    "protocol": "UDP",
    "source_net": "any",
    "destination_net": "any",
    "destination_port": "67-68",
    "description": "Admin VLAN10 - Allow DHCP"
  }
}'

api -X POST "$URL/firewall/filter/addRule" -d '{
  "rule": {
    "enabled": "1",
    "action": "pass",
    "interface": "opt1",
    "direction": "in",
    "ipprotocol": "inet",
    "protocol": "TCP",
    "source_net": "opt1",
    "destination_net": "(self)",
    "destination_port": "CP_Ports",
    "description": "Admin VLAN10 - Allow captive portal"
  }
}'

api -X POST "$URL/firewall/filter/addRule" -d '{
  "rule": {
    "enabled": "1",
    "action": "pass",
    "interface": "opt1",
    "direction": "in",
    "ipprotocol": "inet",
    "protocol": "any",
    "source_net": "__captiveportal_zone_0",
    "destination_net": "any",
    "description": "Admin VLAN10 - Authenticated full access"
  }
}'

api -X POST "$URL/firewall/filter/addRule" -d '{
  "rule": {
    "enabled": "1",
    "action": "block",
    "interface": "opt1",
    "direction": "in",
    "ipprotocol": "inet",
    "protocol": "any",
    "source_net": "opt1",
    "destination_net": "any",
    "description": "Admin VLAN10 - Block all unauthenticated"
  }
}'

# Restricted VLANs
create_restricted_vlan "opt2" "1" "Employees VLAN20"
create_restricted_vlan "opt3" "2" "Clients VLAN30"
create_restricted_vlan "opt4" "3" "Unknown VLAN40"

# Management VLAN - allow all
echo ""
echo "Creating Management VLAN99 rules..."
api -X POST "$URL/firewall/filter/addRule" -d '{
  "rule": {
    "enabled": "1",
    "action": "pass",
    "interface": "opt5",
    "direction": "in",
    "ipprotocol": "inet",
    "protocol": "any",
    "source_net": "opt5",
    "destination_net": "any",
    "description": "Management VLAN99 - Allow all"
  }
}'

# Apply all rules
echo ""
echo "Applying rules..."
api -X POST "$URL/firewall/filter/apply"

echo ""
echo "Done!"
