#!/usr/bin/env bash
# Crea una cuenta del dashboard en el user pool de la pila "induplac" (tarea 68).
# Cognito manda la clave temporal al correo; nadie la ve ni la escribe.
#
#   bash infra/crear_usuario.sh <usuario> <correo> <grupo> <sede>
#   grupo: admin-general | admin-sede | jefe | operario
#   sede:  todas | planta | oficinas
#
# Con el primer admin-general creado, el resto de las cuentas se crean desde el dashboard (Usuarios).
set -euo pipefail
[ $# -eq 4 ] || { sed -n 4,8p "$0"; exit 1; }
USUARIO=$1; CORREO=$2; GRUPO=$3; SEDE=$4
case "$GRUPO" in admin-general|admin-sede|jefe|operario) ;; *) echo "Grupo no válido: $GRUPO"; exit 1;; esac
case "$SEDE" in todas|planta|oficinas) ;; *) echo "Sede no válida: $SEDE"; exit 1;; esac

POOL=$(aws cloudformation describe-stacks --region us-east-1 --stack-name induplac \
  --query "Stacks[0].Outputs[?OutputKey=='UserPoolId'].OutputValue" --output text)
aws cognito-idp admin-create-user --region us-east-1 --user-pool-id "$POOL" --username "$USUARIO" \
  --user-attributes Name=email,Value="$CORREO" Name=email_verified,Value=true Name=custom:sede,Value="$SEDE" \
  --desired-delivery-mediums EMAIL --query "User.UserStatus" --output text
aws cognito-idp admin-add-user-to-group --region us-east-1 --user-pool-id "$POOL" --username "$USUARIO" --group-name "$GRUPO"
echo "Cuenta $USUARIO creada ($GRUPO, $SEDE). La clave temporal llega a $CORREO."
