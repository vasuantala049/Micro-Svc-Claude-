// Every branch: test, build and scan the services that changed.
// main also pushes the images, updates dev, and opens the prod pull request.
// Argo CD does the deploying, so Jenkins has no access to the cluster.
pipeline {
    agent any

    options {
        buildDiscarder(logRotator(numToKeepStr: '20'))
        disableConcurrentBuilds()
        skipDefaultCheckout()
        timeout(time: 90, unit: 'MINUTES')
        timestamps()
    }

    stages {
        stage('Find changes') {
            steps {
                checkout scm
                sh 'git fetch --quiet --no-tags origin +refs/heads/main:refs/remotes/origin/main'
                script {
                    env.SERVICES = sh(script: 'deploy/ci/changed.sh', returnStdout: true).trim().replaceAll(/\s+/, ' ')
                    currentBuild.description = env.SERVICES ?: 'no service changes'
                }
            }
        }

        stage('Test') {
            when { expression { env.SERVICES } }
            steps {
                sh 'for service in $SERVICES; do deploy/ci/test.sh "$service" || exit 1; done'
            }
        }

        stage('Build and scan') {
            when { expression { env.SERVICES } }
            steps {
                sh 'for service in $SERVICES; do deploy/ci/build.sh "$service" || exit 1; done'
            }
        }

        stage('Push') {
            when {
                branch 'main'
                expression { env.SERVICES }
            }
            steps {
                sh 'deploy/ci/push.sh $SERVICES'
            }
        }

        stage('Deploy to dev and propose prod') {
            when {
                branch 'main'
                expression { env.SERVICES }
            }
            steps {
                sh 'deploy/ci/deploy.sh'
            }
        }
    }

    post {
        always {
            sh 'az logout 2>/dev/null || true; docker logout "$ACR_NAME.azurecr.io" >/dev/null 2>&1 || true'
        }
        cleanup {
            deleteDir()
        }
    }
}
