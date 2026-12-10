# TP – Déploiement continu (CD) d'une API FastAPI sur OpenShift (Docker, Terraform, Kubernetes)

**Auteur : Mohamed Amane – IAGI3 (ENSAM Casablanca)**

| Élément | Valeur |
|---|---|
| Dépôt | https://github.com/MohamedAmane/python-fastapi-app (branche `main`) |
| Application en ligne (HTTPS) | https://fastapi-route-mohamed-amane-dev.apps.rm2.thpm.p1.openshiftapps.com |
| Documentation Swagger | https://fastapi-route-mohamed-amane-dev.apps.rm2.thpm.p1.openshiftapps.com/docs |
| Projet OpenShift (`<NAMESPACE>`) | `mohamed-amane-dev` (Red Hat Developer Sandbox) |
| Image Docker Hub (publique) | `amanemohamed/fastapi-app` |
| Run CD vert (Build & Push → Terraform → Kubernetes) | https://github.com/MohamedAmane/python-fastapi-app/actions/runs/48430152036 |
| Dernier run CD vert (état final, commit `a5151e7`) | https://github.com/MohamedAmane/python-fastapi-app/actions/runs/48437675558 |

Fichiers produits : `Dockerfile`, `.dockerignore`, `.github/workflows/ci.yml`, `.github/workflows/cd.yml`,
`terraform/main.tf`, `k8s/deployment.yml`, `k8s/service.yml`, `k8s/route.yml`, endpoint `/medicine` dans `app/main.py`.

> Note : Le Sandbox supprime les pods après 12 h et expire au bout de 30 jours. Si l'URL ne répond plus, il suffit de relancer le workflow CD.

---

## Partie 1 – Préparation

- **GitHub** : il ne reste que `ci.yml` dans `.github/workflows` (commit `dee3382`). Le `.gitignore` exclut `kubeconfig-ci.yaml`, `*.tfstate`, `*.tfstate.*`, `tfplan` et `.terraform/`.
- **OpenShift** : la connexion s'est faite avec `oc login --web`. Ensuite, `oc whoami` renvoie `mohamed-amane`, `oc project` renvoie `mohamed-amane-dev`, et `kubeconfig-ci.yaml` contient bien `server: https://api.rm2.thpm.p1.openshiftapps.com:6443`. Le fichier n'est jamais commité.
- **Environment GitHub `production`** : il contient 3 secrets (`DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `KUBECONFIG_CONTENT`), plus la variable de dépôt `OPENSHIFT_NAMESPACE = mohamed-amane-dev`.

## Partie 2 – Docker

L'image est construite et lancée en local (`docker build -t fastapi-app:local .` puis `docker run --rm -p 8000:8000 fastapi-app:local`) :

```
GET /       -> {"message":"the server is now active"}
GET /health -> {"ok":true}
GET /docs   -> HTTP 200
whoami (dans le conteneur) -> appuser
```

L'énoncé attribue `{"ok":true}` à `/docs`. Dans ce projet, c'est la route `/health` qui le renvoie, et `/docs` sert la page Swagger.

## Partie 3 – CI à 4 jobs

![CI 4 jobs](captures/tp-cd-01-ci-4-jobs.jpg)

Le run CI #6 est vert, avec les 4 jobs : Lint & Test, Docker build, Terraform fmt & validate et kubeconform.

## Partie 4 – CD : build & push de l'image

![CD build push](captures/tp-cd-02-cd-build-push.jpg)
![Docker Hub tags](captures/tp-cd-03-dockerhub-tags.jpg)

Docker Hub affiche les tags `latest` et `5c35b73`, qui correspond au SHA court du commit `5c35b73`. Le dépôt est public : *Using 0 of 1 private repositories*.

## Partie 5 – Terraform

**5.3 / 5.4 : création de la ConfigMap**

![Apply created](captures/tp-cd-04-terraform-apply-created.jpg)

```
$ oc get configmap fastapi-config -n mohamed-amane-dev -o yaml
data:
  APP_NAME: fastapi-starter
  ENVIRONMENT: production
```

**5.5 : Terraform sans mémoire.** Après un *Re-run all jobs* du même run, l'Apply échoue :

![already exists](captures/tp-cd-05-terraform-already-exists.jpg)

**5.6 : state dans un Secret Kubernetes** (backend `kubernetes`, `secret_suffix = "fastapi-state"`, `KUBE_NAMESPACE`)

```
$ oc get secrets -n mohamed-amane-dev | grep tfstate
tfstate-default-fastapi-state   Opaque                    1      11s
```

J'ai ensuite relancé le CD deux fois de suite (run #4, attempts 2 et 3). Les deux runs sont verts et le Plan indique *No changes* :

![No changes](captures/tp-cd-06-terraform-no-changes.jpg)

## Partie 6 – Déploiement Kubernetes

![CD 3 jobs](captures/tp-cd-07-cd-3-jobs.jpg)
![Rollout status](captures/tp-cd-08-rollout-status.jpg)
![Pods Running](captures/tp-cd-09-openshift-pods.jpg)

```
$ oc get deployment,pods,svc -n mohamed-amane-dev
deployment.apps/fastapi-deployment   2/2     2            2           24s
pod/fastapi-deployment-8f8fb646f-ctpfq   1/1     Running   0          10s
pod/fastapi-deployment-8f8fb646f-ld27x   1/1     Running   0          23s
service/fastapi-service   ClusterIP   172.30.172.197   <none>        80/TCP    24s

$ oc logs deployment/fastapi-deployment --tail=…
INFO:     10.128.22.2:40278 - "GET /docs HTTP/1.1" 200 OK      <- sondes readiness/liveness

$ oc port-forward svc/fastapi-service 8080:80   puis   curl http://localhost:8080/
{"message":"the server is now active"}
```

## Partie 7 – Route

**7.1 : Route sans TLS.** En HTTP, la page Swagger s'affiche, avec le titre `fastapi-starter` qui vient de la ConfigMap. En HTTPS, la réponse est « Application is not available ».

```
http  /docs -> HTTP 200
https /docs -> HTTP 503  (Application is not available)
```

![HTTP docs](captures/tp-cd-10-route-http-docs.jpg)
![HTTPS not available](captures/tp-cd-11-route-https-not-available.jpg)

Chrome force automatiquement le passage en HTTPS. La capture HTTP a donc été prise avec un autre navigateur, et les codes ci-dessus viennent de `curl`.

**7.2 : TLS edge et redirection.**

```
$ oc get route fastapi-route -n mohamed-amane-dev
fastapi-route   fastapi-route-mohamed-amane-dev.apps.rm2.thpm.p1.openshiftapps.com   fastapi-service   8000   edge/Redirect
https /docs -> HTTP 200
http  /docs -> HTTP 302  Location: https://fastapi-route-mohamed-amane-dev.apps.rm2.thpm.p1.openshiftapps.com/docs
```

![HTTPS docs](captures/tp-cd-12-route-https-docs.jpg)

**Nouvelle API `/medicine`** (commit `16a81e4`, avec son test). Elle a été déployée automatiquement après le push :

```
GET https://fastapi-route-mohamed-amane-dev.apps.rm2.thpm.p1.openshiftapps.com/medicine
-> {"medicines":["paracetamol","ibuprofen","amoxicillin"]}
```

![medicine](captures/tp-cd-13-medicine-online.jpg)

## Partie 8 – La preuve : un `git push` met l'application à jour

**Tableau avant / après (expérience A)**

| Élément | Avant (09/12 23:36) | Après (09/12 23:44) |
|---|---|---|
| Message de l'API (`curl https://<HOST>/`) | `{"message":"the server is now active"}` | `{"message":"Bonjour de Mohamed - version 2"}` |
| Image déployée | `amanemohamed/fastapi-app:16a81e4` | `amanemohamed/fastapi-app:49186ac` |
| Noms des pods | `fastapi-deployment-78897bdb8d-s66q8`, `fastapi-deployment-78897bdb8d-tp2rh` | `fastapi-deployment-8644b97884-46h7c`, `fastapi-deployment-8644b97884-mmdtk` |
| Historique des révisions | 2, 4, 6, 7, 8 | 2, 4, 6, 10, 11, 12, 13 |

**Expérience A : CI rouge, CD ignoré.** Le run CI #16 est rouge parce que `test_root_message` attend l'ancien message. Le run CD #11 qui suit a tous ses jobs *skipped*, et le site sert toujours l'ancien message.

![CI rouge](captures/tp-cd-14-expA-ci-red.jpg)
![test en échec](captures/tp-cd-15-expA-test-failed.jpg)
![CD skipped](captures/tp-cd-16-expA-cd-skipped.jpg)

Après la correction du test (commit `49186ac`), la CI repasse au vert et le CD déploie. Le terminal `oc get pods -w` montre les nouveaux pods `8644b97884-*` passer en `Running`, puis les anciens `78897bdb8d-*` passer en `Terminating` puis `Completed`, un par un (`maxSurge: 1`, `maxUnavailable: 0`).

![version 2](captures/tp-cd-17-expA-version2-online.png)

Voir l'encadré « Incident pendant l'expérience A » plus bas : la première tentative a révélé un bug dans la CI fournie.

**Expérience B : changer l'infrastructure par Git.** Dans `terraform/main.tf`, `APP_NAME` passe à `"api-mohamed"` :

![Plan 1 to change](captures/tp-cd-18-expB-plan-1-to-change.jpg)

```
$ oc get configmap fastapi-config -n mohamed-amane-dev -o yaml
data:
  APP_NAME: api-mohamed
  ENVIRONMENT: production
$ curl -s https://<HOST>/openapi.json | head -c 200
{"openapi":"3.1.0","info":{"title":"api-mohamed","version":"0.1.0"},...
```

![docs title](captures/tp-cd-19-expB-docs-title.jpg)
![openapi title](captures/tp-cd-20-expB-openapi-title.jpg)

## Partie 9 – Échec contrôlé et retour arrière

**9.1 / 9.2 : faute de frappe `app.mainn:app` dans le Dockerfile** (commit `525b8c1`). La CI est verte, mais le CD échoue à l'étape Rollout Status après 120 s :

![CD failed](captures/tp-cd-22-p9-cd-failed.jpg)
![rollout timeout](captures/tp-cd-23-p9-rollout-timeout.jpg)
![CrashLoopBackOff](captures/tp-cd-21-p9-crashloop-console.jpg)

```
$ oc get pods -n mohamed-amane-dev
fastapi-deployment-75499d84c6-tz5fm   0/1     Error     1 (24s ago)   95s
fastapi-deployment-dd749bd55-8dkh7    1/1     Running   0             4m58s
fastapi-deployment-dd749bd55-bz9fc    1/1     Running   0             5m42s
$ oc logs fastapi-deployment-75499d84c6-tz5fm
ERROR:    Error loading ASGI app. Could not import module "app.mainn".
$ oc describe pod …   ->  Exit Code: 3, Restart Count: 1, Back-off restarting failed container
$ curl https://<HOST>/
{"message":"Bonjour de Mohamed - version 2"}     <- l'application reste disponible
```

**9.3 : retour arrière manuel** avec `oc rollout undo` puis `oc rollout status` (« successfully rolled out »), suivi de `git revert HEAD` et d'un push (commit `d467c21`). Le pipeline a ensuite redéployé une version saine.

**9.4 : retour arrière automatique** avec une étape `if: failure()`. J'ai refait la faute (commit `71954ef`) : le job reste rouge, mais l'étape « Retour arrière automatique » remet le cluster sur la version précédente (`1c78b81`). J'ai ensuite corrigé dans Git avec un revert (commit `a5151e7`).

![auto rollback](captures/tp-cd-25-p9-auto-rollback.jpg)

État final : le run CD #18 est vert et l'image `a5151e7` est déployée.

![final](captures/tp-cd-26-final-cd-green.jpg)

---

## Réponses aux questions

**Q1.** Un cluster kind tourne dans le robot et disparaît avec lui à la fin du job. Il n'a pas d'URL publique ni de durée de vie : impossible d'ouvrir l'application dans un navigateur ou de constater, d'un push à l'autre, qu'elle a été mise à jour.

**Q2.** Le kubeconfig donne un accès direct au cluster : dans le dépôt, n'importe quel lecteur pourrait l'utiliser. Un secret d'Environment est chiffré, masqué dans les logs et accessible seulement aux jobs qui déclarent `environment: production`. Un secret est chiffré et jamais affiché ; une variable est en clair et sert aux réglages non sensibles, comme le namespace.

**Q3.** Docker met chaque couche en cache. `requirements.txt` change rarement, le code souvent : si les dépendances sont installées avant de copier le code, une modification du code ne refait que la dernière couche, sans réinstaller les bibliothèques.

**Q4.** En root, une faille dans l'application ou une évasion du conteneur donnerait des droits élevés sur le nœud. OpenShift (SCC `restricted`) refuse par défaut les conteneurs root et les lance avec un UID aléatoire non privilégié. L'image doit donc fonctionner sans root.

**Q5.** C'est le job `k8s-validate` (kubeconform) qui l'arrête. L'erreur apparaît en quelques secondes, avant toute construction ou tout déploiement, sur une pull request et sans toucher au cluster. Au déploiement, l'application serait déjà en cours de mise à jour, avec un pipeline à moitié exécuté.

**Q6.** `workflow_run` peut démarrer après qu'un autre push a modifié `main`. Avec `head_sha`, on construit exactement le commit que la CI a validé. Sans lui, le CD prendrait le dernier commit de `main`, qui n'a peut-être pas encore été testé, voire qui est en échec.

**Q7.** `latest` bouge à chaque build. Le tag SHA est immuable et relie chaque image à un commit précis : on sait ce qui tourne, et un retour arrière peut cibler une version exacte.

**Q8.** L'étape `id: meta` écrit `sha_short=…` dans `$GITHUB_OUTPUT`, ce qui le rend lisible par `steps.meta.outputs.sha_short`. Le job l'expose via `outputs: image_tag`, et un autre job le lit avec `needs.docker-build-push.outputs.image_tag` s'il déclare `needs: [docker-build-push]`.

**Q9.** `validate` vérifie la syntaxe et la cohérence des fichiers, hors ligne. `plan` compare la configuration à l'état réel : il lit le state et interroge le cluster. Seul `plan` a besoin d'accéder au cluster ; c'est pour cela que la CI utilise `init -backend=false` puis `validate`.

**Q10.** Sans `-auto-approve`, `apply` attend un « yes » tapé au clavier, ce qu'aucun robot ne peut faire. Le garde-fou est `plan -out=tfplan` : on applique exactement le plan enregistré et visible dans les logs, et rien d'autre.

**Q11.** Le state est la mémoire de Terraform : la liste des ressources qu'il gère, avec leurs identifiants (ici `mohamed-amane-dev/fastapi-config`) et leurs attributs. En 5.5, il était dans un fichier local sur le robot, détruit à la fin du premier run. Au second run, Terraform croyait que rien n'existait, il a voulu créer la ConfigMap et le cluster a répondu « already exists ».

**Q12.** Il est stocké dans le Secret Kubernetes `tfstate-default-fastapi-state` du namespace, via le backend `kubernetes`. Il ne doit jamais être commité : il peut contenir des valeurs sensibles, il ne supporte pas de verrou dans Git et il serait vite désynchronisé. C'est pourquoi `.gitignore` exclut `*.tfstate`, `*.tfstate.*`, `tfplan` et `.terraform/`.

**Q13.** La `readinessProbe` décide si le pod reçoit du trafic ; la `livenessProbe` redémarre un pod bloqué. C'est la readiness qui empêche un pod défectueux de recevoir du trafic pendant une mise à jour.

**Q14.** Avec `maxUnavailable: 0`, on ne retire jamais un ancien pod tant qu'un nouveau n'est pas prêt. Les utilisateurs gardent toujours au moins 2 pods prêts : aucune coupure.

**Q15.** Un job ne peut lire `needs.<job>.outputs` que si ce job figure dans son propre `needs`, même s'il dépend déjà de lui indirectement. `k8s-deploy` a besoin de `image_tag`, il doit donc déclarer `docker-build-push`.

**Q16.** Le Service est une adresse interne stable (ClusterIP) qui répartit le trafic entre les pods. La Route est l'adresse publique, gérée par le routeur OpenShift, qui envoie le trafic Internet vers ce Service. La Route a besoin du Service comme cible, et le Service seul n'est pas joignable depuis Internet.

**Q17.** La Route n'avait pas de bloc `tls` : le routeur ne savait servir que le HTTP pour cet hôte. En HTTPS, aucune route ne correspondait, d'où le 503 « Application is not available ». Le problème venait de la Route, pas des pods.

**Q18.** `workflow_run` déclenche le CD chaque fois que la CI se termine, en succès comme en échec (`types: [completed]`). Ce sont les lignes `if: ${{ github.event.workflow_run.conclusion == 'success' }}` qui font passer les jobs en *skipped*.

**Q19.** Les variables de la ConfigMap sont injectées par `envFrom` au démarrage du conteneur, et `Settings()` les lit une seule fois au lancement. Les pods existants gardent l'ancien `APP_NAME` : seuls les nouveaux pods créés par le déploiement voient la nouvelle valeur.

**Q20.** Au bout de 120 s, `rollout status` échoue et le job devient rouge. Comme le nouveau pod n'a jamais été prêt (readiness), il ne reçoit aucun trafic, et `maxUnavailable: 0` a gardé les anciens pods en service.

**Q21.** `oc rollout undo` ne corrige que le cluster. Git contient toujours la faute, et le prochain push la redéploierait. Il faut corriger la source de vérité avec `git revert` puis `git push`.

---

## Écarts avec l'énoncé et limites

1. **CI incomplète dans l'énoncé** : seuls 2 jobs étaient fournis. J'ai écrit `terraform-validate` (`fmt -check`, `init -backend=false`, `validate`) et `k8s-validate` (kubeconform avec `-ignore-missing-schemas`, car la Route OpenShift n'a pas de schéma dans le catalogue par défaut).
2. **`pytest-cov` ajouté** dans la CI : le `pyproject.toml` du projet passe `--cov` à pytest, qui échouerait sans ce plugin.
3. **Bug dans la condition de test de la CI fournie** : `ls tests test_*.py *_test.py` renvoie un code d'erreur dès qu'un des motifs ne trouve rien. Les tests étaient donc silencieusement ignorés (« No tests found, skipping »). C'est corrigé dans le commit `ac55268` par `[ -d tests ] || ls …`.
4. **Namespace et contexte du professeur retirés** (`mrlabied-dev`) : j'utilise `vars.OPENSHIFT_NAMESPACE` (variables `NAMESPACE`, `TF_VAR_namespace_name` et `KUBE_NAMESPACE`), et le contexte de mon kubeconfig dans `main.tf`.
5. **`insecure = true` retiré du provider** : le certificat de l'API du Sandbox est valide.
6. **Kubeconfig écrit avant `terraform init`** : c'est nécessaire dès que le backend `kubernetes` est actif. L'annexe de l'énoncé fait `init` avant.
7. **`terraform init` relancé jusqu'à 3 fois** : le registre Terraform a dépassé son délai deux fois depuis les runners GitHub (runs CI #9 et #10). Ce n'est pas une erreur de code.
8. **Déploiement en un seul `apply`** : avec `kubectl apply` (image `:latest` du manifeste) suivi de `kubectl set image`, chaque déploiement créait deux révisions. En 9.3, `oc rollout undo` est revenu sur la révision intermédiaire `:latest`, qui servait une ancienne image en cache. Le job écrit maintenant l'image taguée par le SHA dans le manifeste, sur le robot uniquement, avec `sed` comme le décrit le texte de l'énoncé, puis fait un seul `apply`. On obtient une révision par déploiement, et le retour arrière revient bien à la version précédente.

**Incident pendant l'expérience A** : à cause du bug n°3, le premier push (`7e672a2`, message modifié sans changer le test) a eu une CI **verte**. Le CD #10 a démarré ; je l'ai annulé, mais l'image avait déjà été changée. J'ai remis le cluster sur la version précédente à la main (`oc rollout undo --to-revision=8`), puis corrigé la CI. Le push suivant (`ac55268`) contenait encore le nouveau message et l'ancien test : il a donné la CI rouge (#16) et le CD ignoré (#11) attendus.

**Fichier ajouté par erreur** : un brouillon de workflow personnel (`strat.yml`) a été commité par erreur dans `e21a6a3`, puis retiré de Git dans `6eff746`. Il a produit quelques runs en échec sur `main` pendant cet intervalle.

**Quota de téléchargement d'images du Sandbox** : deux déploiements (run CD #16 et première tentative du run #18) ont dépassé les 120 s. Le cluster n'arrivait pas à télécharger l'image (`toomanyrequests` sur le miroir de registre utilisé par le Sandbox). Les deux fois, l'étape `if: failure()` a remis la version précédente : l'application est restée en ligne. Une relance du job a suffi.

![rollback réel](captures/tp-cd-24-p9-real-auto-rollback-pull-quota.jpg)
