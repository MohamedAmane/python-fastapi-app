# TP 8 – Stratégies GitHub Actions : réponses (Q1 à Q5)

Workflow : [.github/workflows/tp-strategies.yml](.github/workflows/tp-strategies.yml), lancé manuellement (`workflow_dispatch`) sur la branche `feature/tp-strategies`. Les captures sont dans le dossier [captures/](captures/).

| Run | Commit | Configuration testée | Résultat |
|---|---|---|---|
| #1 | `4569dbe` | Partie 1 – matrice de base | ✅ 6 jobs réussis |
| #2 | `358b973` | Partie 2 – `exclude` + `include` | ✅ 6 jobs réussis (dont ubuntu / 3.14) |
| #3 | `3a7fd20` | Q3 – tentative d'exclure ubuntu / 3.14 | ✅ 6 jobs : le job 3.14 est toujours là |
| #4 | `1963bfc` | Partie 3 – `test_break.py` + `fail-fast: true` | ❌ 4 réussis, 1 échoué, 1 annulé |
| #5 | `d745853` | Partie 3 – `test_break.py` + `fail-fast: false` | ❌ 4 réussis, 2 échoués, 0 annulé |
| #6 | `f54f1ab` | Partie 4 – `max-parallel: 2` (test_break supprimé) | ✅ 6 jobs réussis, 2 à la fois |

> Remarque : le squelette de l'énoncé installe seulement `requirements-dev.txt`. Ce fichier ne contient pas `fastapi`, `uvicorn` ni `pydantic-settings`, donc `pytest` échouerait à l'import de l'application. J'installe donc les deux fichiers (`pip install -r requirements-dev.txt -r requirements.txt`), comme dans le workflow CI existant.

---

**Q1. Combien de jobs sont générés ? Donnez la liste des combinaisons.**

GitHub génère le **produit cartésien** des deux axes : 2 OS × 3 versions = **6 jobs** (run #1).

| | Python 3.11 | Python 3.12 | Python 3.13 |
|---|---|---|---|
| **ubuntu-latest** | ubuntu-latest / 3.11 | ubuntu-latest / 3.12 | ubuntu-latest / 3.13 |
| **windows-latest** | windows-latest / 3.11 | windows-latest / 3.12 | windows-latest / 3.13 |

Le même job est donc exécuté 6 fois, avec un YAML écrit une seule fois. Dans chaque copie, `${{ matrix.os }}` et `${{ matrix.python-version }}` prennent les valeurs de la combinaison.

---

**Q2. Combien de jobs au total ? Rappel : exclude s'applique avant include.**

**6 jobs** (run #2) :
- matrice de base : 6 combinaisons ;
- `exclude` retire windows-latest / 3.11, il reste **5** ;
- `include` ajoute ubuntu-latest / 3.14 (`experimental: true`), on arrive à **6**.

Jobs obtenus : ubuntu / 3.11, ubuntu / 3.12, ubuntu / 3.13, ubuntu / 3.14, windows / 3.12, windows / 3.13.

Grâce à `continue-on-error: ${{ matrix.experimental == true }}`, un échec du job 3.14 ne ferait pas échouer le workflow. Les 5 autres jobs, où `matrix.experimental` n'est pas défini, ont `continue-on-error: false` et restent bloquants.

---

**Q3. Que se passerait-il si vous tentiez d'exclure la combinaison 3.14 ? Pourquoi ?**

**Rien : le job ubuntu / 3.14 est quand même exécuté, et GitHub ne signale aucune erreur.** Je l'ai vérifié avec le run #3 : j'ai ajouté `- os: ubuntu-latest / python-version: "3.14"` dans `exclude`, et le run a toujours produit 6 jobs, dont *Test (ubuntu-latest, Python 3.14)*. Capture : `captures/tp8-q3-exclusion-3.14-sans-effet.jpg`.

Pourquoi : GitHub calcule la matrice dans cet ordre :
1. il fait le produit cartésien des axes (`os` × `python-version`) ;
2. il applique `exclude` **sur ce produit**. Or `"3.14"` ne fait pas partie de l'axe `python-version`, donc l'exclusion ne correspond à aucune combinaison et n'a aucun effet ;
3. il ajoute ensuite les combinaisons de `include`, **après** l'exclusion. Elles ne peuvent donc jamais être retirées par `exclude`.

Pour supprimer ce job, il faut retirer l'entrée de `include`.

---

**Q4. Quelle est la différence observée ? Dans quel cas choisiriez-vous true ? false ?**

Pour provoquer un échec contrôlé, j'ai ajouté `tests/test_break.py`, qui échoue uniquement sur Windows. Je l'ai supprimé ensuite (commit `33d6930`).

| | `fail-fast: true` (run #4) | `fail-fast: false` (run #5) |
|---|---|---|
| Réussis | ubuntu 3.11, 3.12, 3.13, 3.14 (4) | ubuntu 3.11, 3.12, 3.13, 3.14 (4) |
| Échoués | windows / 3.12 (1) | windows / 3.12 **et** windows / 3.13 (2) |
| Annulés | **windows / 3.13** (1), avec le message *« The strategy configuration was canceled because "test.windows-latest_3_12" failed »* | aucun |

**Différence :**
- Avec `fail-fast: true`, dès qu'un job de la matrice échoue, GitHub **annule tous les jobs encore en cours ou en attente**. Les jobs Ubuntu, plus rapides, étaient déjà terminés et n'ont pas été touchés. En revanche, windows / 3.13, qui tournait encore, a été annulé. On ne sait donc pas s'il aurait réussi.
- Avec `fail-fast: false`, chaque job va **jusqu'au bout**, quel que soit le résultat des autres. On obtient le résultat complet : les deux versions Windows échouent, toutes les versions Ubuntu passent.

**Quand choisir :**
- **`true`** quand on veut un retour rapide et économiser des minutes de runner, et qu'un seul échec suffit à rejeter le changement. Exemple : une PR, où il faut corriger avant de fusionner de toute façon.
- **`false`** quand on veut le **diagnostic complet** de la compatibilité. Exemples : savoir précisément quels OS et versions cassent, une CI de nuit ou de release, une matrice avec des combinaisons expérimentales. On voit tout de suite qu'un problème touche « tout Windows » et pas une seule version.

---

**Q5. Donnez deux raisons d'utiliser max-parallel en entreprise.**

Avec `max-parallel: 2`, on voit dans le run #6 que seuls **2 jobs tournent en même temps** pendant que les 4 autres restent *en attente*. Ils démarrent au fur et à mesure que des places se libèrent. Capture : `captures/tp8-partie4-max-parallel-2-en-cours.jpg`.

1. **Maîtriser la consommation des runners et les coûts.** Le nombre de jobs simultanés est limité par le plan GitHub, ou par le nombre de runners auto-hébergés. Une grosse matrice lancée sans limite monopolise tous les runners de l'organisation et bloque les pipelines des autres équipes. Elle peut aussi faire exploser la facture de minutes sur les runners payants (Windows et macOS coûtent plus cher).
2. **Protéger les ressources partagées en aval.** Si les jobs de tests ou de déploiement utilisent une base de données de test, un environnement de staging, une API externe avec un quota (rate limit) ou un service sous licence (nombre de connexions limité), trop de jobs en parallèle provoquent des conflits, des tests instables ou des erreurs 429. `max-parallel` limite la charge envoyée à ces systèmes.

Autres usages : déployer progressivement sur plusieurs régions ou serveurs (par lots), ou garder une capacité disponible pour des pipelines prioritaires.
