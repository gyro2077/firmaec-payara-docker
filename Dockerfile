# =================================================================
# DOCKERFILE PARA EJECUTAR FIRMAEC EN PAYARA SERVER 6
# =================================================================

# 1. Imagen base oficial Payara Server 6 con JDK 17 (Jakarta EE 10)
FROM payara/server-full:6.2024.9-jdk17

# 2. Copiar el driver JDBC de PostgreSQL a la librería de Payara
# (equivalente al module add de WildFly, pero aquí es solo un COPY)
COPY drivers/postgresql-42.7.8.jar ${PAYARA_DIR}/glassfish/domains/domain1/lib/

# 3. Copiar el script de configuración asadmin (post-boot)
# Payara ejecuta automáticamente el archivo que esté en ${POSTBOOT_COMMANDS}
COPY config/post-boot-commands.asadmin ${POSTBOOT_COMMANDS}

# 4. Copiar los artefactos .war al directorio de despliegue automático
# Payara desplegará todo lo que haya en ${DEPLOY_DIR} después de ejecutar el script
COPY artifacts/firmadigital-api.war ${DEPLOY_DIR}
COPY artifacts/firmadigital-servicio.war ${DEPLOY_DIR}

# 5. Ajustar permisos para evitar problemas de 'Permission denied'
USER root
RUN chown -R payara:payara ${PAYARA_DIR}/glassfish/domains/domain1/lib/ \
    && chown payara:payara ${POSTBOOT_COMMANDS} \
    && chown -R payara:payara ${DEPLOY_DIR}
USER payara

# =================================================================
# FIN DEL DOCKERFILE
# =================================================================
