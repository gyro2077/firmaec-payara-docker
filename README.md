# FirmaEC en Payara Server 6 con Docker

Este repositorio contiene todo lo necesario para levantar **FirmaEC** (módulos `firmadigital-servicio` y `firmadigital-api`) en **Payara Server 6 con JDK 17**, usando **Docker** y **PostgreSQL 15**.

Funciona tanto en **Linux** como en **Windows** (Docker Desktop / WSL).

---

## 1. Arquitectura general

La pila queda así:

- **Payara Server 6.2024.9 (JDK 17)**  
  - Despliega:
    - `firmadigital-servicio.war` → lógica de firma, validación, CRL, etc.  
    - `firmadigital-api.war` → API que expone servicios de FirmaEC hacia otras aplicaciones.
  - Pool JDBC: `FirmaDigitalPool`
  - Recursos JNDI:
    - `jdbc/FirmaDigitalDS`
    - `jdbc/FirmaDigitalDS__pm`

- **PostgreSQL 15 (Alpine)**  
  - BD: `firmadigital`  
  - Usuario: `firmadigital`  
  - Password: `supersecretpassword` (puede cambiarse)

Todo se orquesta con `docker compose`.

---

## 2. Requisitos previos

### En Linux

- Docker
- Docker Compose v2 (`docker compose` ya integrado en Docker moderno)
- Git (opcional, si vas a clonar el repo)

### En Windows

- [Docker Desktop](https://www.docker.com/products/docker-desktop/)
- PowerShell **o** WSL (Ubuntu recomendado)
- Git opcional

Puedes verificar:

```bash
docker --version
docker compose version
````

---

## 3. Estructura del proyecto

La estructura esperada del repo es:

```text
firmaec-payara-docker/
├─ Dockerfile
├─ docker-compose.yml
├─ config/
│  └─ post-boot-commands.asadmin
├─ drivers/
│  └─ postgresql-42.7.8.jar
└─ artifacts/
   ├─ firmadigital-servicio.war
   └─ firmadigital-api.war
```

### Carpetas importantes

* `artifacts/`
  Coloca aquí los `.war` ya compilados:

  * `firmadigital-servicio.war`
  * `firmadigital-api.war`

* `drivers/`
  Driver JDBC de PostgreSQL (ejemplo usado):

  ```text
  postgresql-42.7.8.jar
  ```

* `config/post-boot-commands.asadmin`
  Script que Payara ejecuta al iniciar para crear el **pool JDBC**, los **recursos JNDI** y la propiedad del sistema que usa la API.

---

## 4. Configuración de Payara (post-boot)

El archivo `config/post-boot-commands.asadmin` es el corazón de la configuración automática.

Ejemplo de contenido final:

```bash
# =================================================================
# SCRIPT DE CONFIGURACIÓN AUTOMÁTICA DE PAYARA PARA FIRMAEC
# =================================================================

# 1) Pool JDBC hacia PostgreSQL
create-jdbc-connection-pool \
   --datasourceclassname org.postgresql.ds.PGSimpleDataSource \
   --restype javax.sql.DataSource \
   --ping=true \
   --property user=${POSTGRES_USER}:password=${POSTGRES_PASSWORD}:databaseName=${POSTGRES_DB}:serverName=db:portNumber=5432 \
   FirmaDigitalPool

# 2) Recursos JDBC que la app espera (JNDI)
create-jdbc-resource --connectionpoolid FirmaDigitalPool jdbc/FirmaDigitalDS
create-jdbc-resource --connectionpoolid FirmaDigitalPool jdbc/FirmaDigitalDS__pm

# 3) Propiedad de sistema para firmadigital-api
# La API necesita saber dónde está el servicio
create-system-properties "firmadigital-servicio.url=http://app:8080/firmadigital-servicio"

# =================================================================
# FIN DEL SCRIPT
# =================================================================
```

> **Nota:**
>
> * `serverName=db` debe coincidir con el nombre del servicio de Postgres en `docker-compose.yml`.
> * Las variables `${POSTGRES_USER}`, `${POSTGRES_PASSWORD}`, `${POSTGRES_DB}` las inyecta Docker al contenedor.

---

## 5. Dockerfile

El `Dockerfile` usa la imagen oficial de Payara y copia el driver, el script y los `.war`:

```dockerfile
FROM payara/server-full:6.2024.9-jdk17

# Driver JDBC de PostgreSQL
COPY drivers/postgresql-42.7.8.jar ${PAYARA_DIR}/glassfish/domains/domain1/lib/

# Script de configuración post-boot
COPY config/post-boot-commands.asadmin ${POSTBOOT_COMMANDS}

# Despliegue automático de los .war
COPY artifacts/firmadigital-api.war ${DEPLOY_DIR}
COPY artifacts/firmadigital-servicio.war ${DEPLOY_DIR}

# Ajustar permisos
USER root
RUN chown -R payara:payara ${PAYARA_DIR}/glassfish/domains/domain1/lib/ \
    && chown payara:payara ${POSTBOOT_COMMANDS} \
    && chown -R payara:payara ${DEPLOY_DIR}
USER payara
```

---

## 6. docker-compose.yml

```yaml
version: "3.9"

services:
  db:
    image: postgres:15-alpine
    container_name: firmaec-db
    hostname: db
    environment:
      POSTGRES_DB: firmadigital
      POSTGRES_USER: firmadigital
      POSTGRES_PASSWORD: supersecretpassword
    volumes:
      - postgres_data:/var/lib/postgresql/data
    ports:
      - "5432:5432"
    networks:
      - firmaec-net

  app:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: firmaec-app
    hostname: app
    ports:
      - "8080:8080"  # Aplicaciones
      - "4848:4848"  # Consola administrativa Payara
    environment:
      POSTGRES_DB: firmadigital
      POSTGRES_USER: firmadigital
      POSTGRES_PASSWORD: supersecretpassword
    networks:
      - firmaec-net
    depends_on:
      - db

volumes:
  postgres_data:
    driver: local

networks:
  firmaec-net:
    driver: bridge
```

Si quieres cambiar usuario/contraseña de la BD, hazlo aquí y **asegúrate de que coincida** con lo que usa el script `post-boot-commands.asadmin`.

---

## 7. Cambios realizados sobre el código de FirmaEC

Al migrar de **WildFly** a **Payara** aparecieron varios problemas que se corrigieron. Es importante documentarlos por si alguien recompila los `.war`.

### 7.1. DataSource y Pool JDBC

**Problema original:**

* El pool JDBC fallaba con errores como:

  * *“Must specify either datasource-classname or driver-classname”*
  * *“class org.postgresql.ds.PGConnectionPoolDataSource cannot be cast to javax.sql.DataSource”*

**Causa:**

* Configuración incompatible entre lo que usaba WildFly y lo que Payara espera.
* `PGConnectionPoolDataSource` no funcionaba bien con la combinación de `restype` y el adaptador de Payara.

**Solución aplicada:**

* Usar `org.postgresql.ds.PGSimpleDataSource` como `datasourceclassname`.
* Mantener `--restype javax.sql.DataSource`.
* Dejar que Payara gestione el pooling interno.

```bash
create-jdbc-connection-pool \
   --datasourceclassname org.postgresql.ds.PGSimpleDataSource \
   --restype javax.sql.DataSource \
   ...
   FirmaDigitalPool
```

---

### 7.2. JNDI: `java:/FirmaDigitalDS` → `jdbc/FirmaDigitalDS`

**Problema original:**

* Durante el despliegue del `firmadigital-servicio.war` aparecían errores de:

  * `Lookup failed for 'java:comp/env/.../ds'`
  * `jakarta.ejb.CreateException: Initialization failed for Singleton ServicioDescargaCrl/ServicioEliminacionDocumento`

**Causa:**

* En WildFly, el datasource se registraba como `java:/FirmaDigitalDS`.
* En Payara, los recursos JDBC se exponen normalmente como `jdbc/NombreRecurso`.

**Cambios en código:**

En clases como `ServicioEliminacionDocumento` (y otras que usaban `@Resource`):

Antes:

```java
@Resource(lookup = "java:/FirmaDigitalDS")
private DataSource ds;
```

Después:

```java
@Resource(lookup = "jdbc/FirmaDigitalDS")
private DataSource ds;
```

Se recompilaron los proyectos con Maven (`mvn clean package`) y se regeneraron los `.war`.

> **Importante:**
> Verificar que `persistence.xml` también use `jdbc/FirmaDigitalDS` como `jta-data-source` si aplica.

---

### 7.3. Servicio de eliminación y tabla `documento`

Una vez que el DS funciona, el EJB `ServicioEliminacionDocumento` se inicializa correctamente, pero si la base de datos está vacía aparecen logs tipo:

```text
ERROR: relation "documento" does not exist
```

Esto **no impide el despliegue**, pero indica que:

* No se ha creado el esquema/tablas de FirmaEC en la BD (`documento`, etc).

**Opciones:**

* Cargar el esquema original de FirmaEC en PostgreSQL (SQL oficial del proyecto).
* O comentar/desactivar temporalmente el código de eliminación si solo se quiere probar endpoints básicos.

---

### 7.4. Descarga de CRL

El EJB `ServicioDescargaCrl` intenta descargar CRLs de varias URLs externas.
Como muchas ya no existen o no responden, se ven logs `SEVERE` por 404, timeout o conexión rechazada.

Ejemplo:

```text
Error al descargar CRL de https://www.icert.fje.gob.ec/crl/icert.crl: Error en conexion HTTP con codigo de respuesta 404...
```

Esto **no rompe la aplicación**, solo ensucia los logs. Para producción real deberían actualizarse esas URLs.

---

## 8. Cómo levantar el entorno (Linux / Windows)

### 8.1. Clonar o copiar el proyecto

```bash
git clone <URL_DEL_REPO> firmaec-payara-docker
cd firmaec-payara-docker
```

Copiar:

* `firmadigital-servicio.war` y `firmadigital-api.war` → `artifacts/`
* `postgresql-42.7.8.jar` → `drivers/`

Revisar que `config/post-boot-commands.asadmin` tenga el contenido correcto.

---

### 8.2. Construir la imagen

```bash
docker compose build
```

Esto:

* Construye la imagen de Payara con el driver y los `.war` ya copiados.

---

### 8.3. Levantar la pila

```bash
docker compose up -d
```

Para ver los logs:

```bash
docker compose logs -f app
```

Lo que queremos ver:

* Mensajes de `Boot Command deploy returned with result SUCCESS` para:

  * `firmadigital-servicio`
  * `firmadigital-api`
* Mensaje de ping exitoso del pool:

  ```text
  Attempting to ping during JDBC Connection Pool Creation : FirmaDigitalPool - Succeeded.
  ```

Para parar todo:

```bash
docker compose down
```

Para borrar también los datos de la BD:

```bash
docker compose down -v
```

---

## 9. Pruebas rápidas de que el servicio responde

### 9.1. Consola de administración de Payara

Abrir en el navegador:

* `http://localhost:4848`

Con eso puedes ver en **Applications** que estén desplegados:

* `firmadigital-servicio`
* `firmadigital-api`

---

### 9.2. Endpoint `/version` de firmadigital-servicio

El WADL indica:

* Ruta base: `http://localhost:8080/firmadigital-servicio/`
* Recurso: `version`
* Método: `POST`
* Content-Type: `application/x-www-form-urlencoded`
* Parámetro: `base64` (puede ir vacío)

#### Ver métodos soportados

```bash
curl -i -X OPTIONS http://localhost:8080/firmadigital-servicio/version
```

Deberías ver algo como:

```text
Allow: POST, OPTIONS
Content-Type: application/vnd.sun.wadl+xml
```

#### Llamar al servicio

```bash
curl -i -X POST \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "base64=" \
  http://localhost:8080/firmadigital-servicio/version
```

Respuesta esperada:

* `HTTP/1.1 200 OK`
* `Content-Type: text/plain`
* Cuerpo: versión de FirmaEC (por ejemplo `2.1.0` o similar).

Si llamas sin `Content-Type` o sin `base64`, verás un `HTTP 500` con:

```text
The @FormParam is utilized when the content type of the request entity is not application/x-www-form-urlencoded
```

Eso es comportamiento esperado del servicio (no de Payara).

---

## 10. Resumen rápido de lo que se hizo

1. **Migración de WildFly a Payara 6 + JDK 17** usando Docker.
2. **Creación de pool JDBC `FirmaDigitalPool`** con `PGSimpleDataSource` y variables de entorno para Postgres.
3. **Creación de recursos JDBC `jdbc/FirmaDigitalDS` y `jdbc/FirmaDigitalDS__pm`** vía `post-boot-commands.asadmin`.
4. **Ajuste de JNDI en el código de FirmaEC**, cambiando `java:/FirmaDigitalDS` → `jdbc/FirmaDigitalDS` en los `@Resource`.
5. **Recompilación de los módulos** con Maven para usar Jakarta EE 10 / Payara 6 y generar nuevos `.war`.
6. Verificación de despliegue correcto en Payara y prueba del endpoint `/firmadigital-servicio/version` con `curl`.

Con este README, cualquier compañero con Docker (en Linux o Windows) debería poder:

* Construir la imagen.
* Levantar la pila.
* Ver que `firmadigital-servicio` y `firmadigital-api` están desplegados.
* Probar al menos el endpoint de versión.

---

```