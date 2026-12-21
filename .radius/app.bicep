extension radius

param environment string

@secure()
param mysqlDbPassword string

@secure()
param registryUsername string

@secure()
param registryPassword string

var mysqlUsername = 'myadmin'

resource todoApp 'Radius.Core/applications@2025-08-01-preview' = {
  name: 'todo-app'
  properties: {
    environment: environment
  }
}

// The mysql2 pool reads the host and password from settings but sets no TLS
// option, so the connection stays unencrypted.
resource mysqlDb 'Radius.Data/mySqlDatabases@2025-08-01-preview' = {
  name: 'mysql'
  properties: {
    environment: environment
    application: todoApp.id
    codeReference: 'backend/src/persistence/mysql.js#L31'
    database: 'todos'
    username: mysqlUsername
    password: mysqlDbPassword
    tls: 'optional'
  }
}

resource appSecrets 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'app-secrets'
  properties: {
    environment: environment
    application: todoApp.id
    codeReference: 'backend/src/persistence/mysql.js#L9'
    data: {
      mysqlPassword: {
        value: mysqlDbPassword
      }
    }
  }
}

// Do not change this name. The deploy workflow configures the containerImages Recipe to read it.
resource registryCreds 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'radius-ghcr-registry-creds'
  properties: {
    environment: environment
    application: todoApp.id
    // The graph hides this secret, so its reference needs no line.
    codeReference: '.radius/app.bicep'
    data: {
      username: {
        value: registryUsername
      }
      password: {
        value: registryPassword
      }
    }
  }
}

// The final stage bundles the built React client into the backend.
resource backendImage 'Radius.Compute/containerImages@2025-08-01-preview' = {
  name: 'backend-image'
  properties: {
    environment: environment
    application: todoApp.id
    codeReference: 'Dockerfile#L99'
    build: {
      source: 'git::https://github.com/kachawla/getting-started-todo-app.git?ref=55680777bc46c59d3fe0ab9ff7e79ee947d0c757'
      platforms: [
        'linux/amd64'
      ]
    }
  }
  dependsOn: [
    registryCreds
  ]
}

resource backendContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'backend'
  properties: {
    environment: environment
    application: todoApp.id
    codeReference: 'backend/src/index.js#L21'
    containers: {
      backend: {
        image: backendImage.properties.imageReference
        ports: {
          web: {
            containerPort: 3000
          }
        }
        env: {
          MYSQL_HOST: {
            value: mysqlDb.properties.host
          }
          MYSQL_USER: {
            value: mysqlUsername
          }
          MYSQL_DB: {
            value: mysqlDb.properties.database
          }
          MYSQL_PASSWORD: {
            valueFrom: {
              secretKeyRef: {
                secretName: appSecrets.name
                key: 'mysqlPassword'
              }
            }
          }
        }
        volumeMounts: [
          {
            volumeName: 'mysqlDbCa'
            mountPath: '/etc/ssl/rds/mysql'
          }
        ]
      }
    }
    volumes: {
      mysqlDbCa: {
        secretName: '${length(mysqlDb.name) <= 43 && mysqlDb.name == toLower(mysqlDb.name) ? mysqlDb.name : '${toLower(take(mysqlDb.name, 29))}-${uniqueString(mysqlDb.name)}'}-mysql-rds-ca'
      }
    }
  }
}
