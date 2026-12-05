# מכונת סריקה reNgine-ng - CYBEROOT

הקוד מבוסס על reNgine-ng v2.2.1, הגרסה שהקהילה ממשיכה לתחזק (Security-Tools-Alliance). הפרויקט המקורי של yogeshojha כבר לא מתוחזק. מעל הבסיס נוספו הקשחות ובקרות GRC של CYBEROOT.

## 1. מה שונה מה-upstream

| שינוי | קובץ | סיבה |
|---|---|---|
| תוצאות סריקה (`/media/`) דורשות התחברות | `docker/proxy/config/rengine.conf`, `web/reNgine/common_views.py` | ב-upstream צילומי מסך, דוחות וקבצי סריקה הוגשו לכל מי שהגיע לשרת, בלי אימות |
| אין יותר סיסמאות ברירת מחדל ב-`.env-dist` | `.env-dist` | הסיסמאות שם ציבוריות. השדות ריקים, וההתקנה נכשלת אם לא נוצרו סודות (Fail-closed) |
| עוגיות Session ו-CSRF רק על HTTPS, ו-Session מוגבל ל-8 שעות | `web/reNgine/settings.py` | ISO 27001 A.8.5. הזמן ניתן לשינוי ב-`SESSION_COOKIE_AGE` |
| TLS 1.3 וכותרות אבטחה (HSTS, nosniff, Referrer-Policy) | `rengine.conf` | הקשחת שכבת התעבורה |
| כתובת ההאזנה של ממשק הניהול ניתנת להגדרה (`RENGINE_BIND_IP`) | `docker/docker-compose.yml`, `Makefile` | מאפשר גישה דרך VPN בלבד |
| הוסרו Workflows שמפרסמים Images ל-registry של upstream | `.github/workflows` | לא רלוונטיים ל-Fork ועלולים להיכשל או לדלוף |
| Dependabot וסריקות אבטחה ב-CI | `.github/dependabot.yml`, `.github/workflows/security-scan.yml` | ניהול חולשות רציף |

## 2. דרישות שרת

| פריט | מינימום | מומלץ |
|---|---|---|
| מערכת הפעלה | Ubuntu 22.04 LTS | Ubuntu 24.04 LTS |
| CPU / RAM | 4 vCPU / 8GB | 8 vCPU / 16GB |
| דיסק | 100GB SSD, מוצפן | 200GB SSD, מוצפן |
| רשת | IP קבוע, יציאה חופשית לאינטרנט | IP ייעודי לסריקות שנמסר ללקוחות לצורך Whitelist |

- יש לוודא שתנאי השימוש (AUP) של ספק הענן מתירים סריקות אבטחה מורשות.
- כדי להשתמש ב-Images המוכנים, המשתמש שמריץ את ההתקנה חייב להיות עם UID 1000. זה המשתמש הראשון שנוצר ב-Ubuntu. אחרת הבנייה תהיה מקוד המקור (30 עד 60 דקות).

## 3. פריסה

```bash
# כמשתמש רגיל (UID 1000), לא כ-root
git clone -b claude/inspiring-einstein-8g3swx https://github.com/Elicyberoot/rengine ~/rengine
cd ~/rengine
sudo ./cyberoot/deploy.sh --domain scan.cyberoot.co.il --admin-cidr <IP משרד>/32,<IP VPN>/32 --admin-email <מייל>
```

אפשרות מומלצת: גישה דרך VPN בלבד (Tailscale או WireGuard):

```bash
sudo ./cyberoot/deploy.sh --domain scan.internal --bind-ip <כתובת ה-VPN של השרת>
```

מה הסקריפט עושה:
1. מתקין Docker ו-Compose.
2. יוצר `.env` עם סודות אקראיים (DB, Admin, CA) והרשאות 600. בהרצה חוזרת הוא שומר את הסודות הקיימים, כך שבסיס הנתונים נשאר קריא.
3. מגביל את הגישה לפורטים 443 ו-8082 לכתובות המורשות, דרך שרשרת DOCKER-USER. ufw לא חוסם פורטים של Docker.
4. מריץ את ההתקנה הלא-אינטראקטיבית של reNgine-ng.
5. מגדיר גיבוי יומי בשעה 02:30 (שמירה ל-30 יום) ועדכון יומי של תבניות nuclei בשעה 04:15.
6. מפעיל עדכוני אבטחה אוטומטיים של מערכת ההפעלה.

הסיסמה הראשונית נשמרת ב-`/root/rengine-credentials.txt`. אחרי הכניסה הראשונה: להחליף את הסיסמה, לשמור אותה בכספת הסיסמאות ולמחוק את הקובץ.

## 4. אחרי ההתקנה - חובה

- [ ] להחליף את סיסמת המנהל
- [ ] ליצור משתמש אישי לכל עובד. לא לעבוד עם חשבון משותף (ISO 27001 A.5.16, SOC 2 CC6.1)
- [ ] להגדיר מפתחות API לכלים (Chaos, GitHub, Shodan, Netlas) ולשמור אותם בכספת
- [ ] להעביר עותק של הגיבויים לאחסון חיצוני מוצפן
- [ ] לרשום את השרת ב-Asset Inventory
- [ ] לבדוק שחזור מגיבוי לפחות פעם ברבעון (SOC 2 A1.3)

## 5. סיכונים שנותרו (Risk Register)

| # | סיכון | חומרה | בקרה מפצה | טיפול מתוכנן |
|---|---|---|---|---|
| R1 | Django 3.2 בסוף תמיכה, עם 13 חולשות ידועות. בסך הכול 43 חולשות ידועות ב-7 חבילות Python (נכון ל-12/2026, בדיקת pip-audit) | גבוה | ממשק הניהול לא חשוף לאינטרנט (Allowlist או VPN), כל המשתמשים מאומתים | מעבר ל-reNgine-ng 3.0 (Django 5.2 LTS, Python 3.12) כשהגרסה תצא כיציבה. כרגע היא בענף `release/3.0.0` |
| R2 | langchain 0.1.0 עם חולשות ידועות | בינוני | שימוש ב-LLM מקומי (Ollama) בלבד, בלי שליחת מידע החוצה | ייפתר במעבר ל-3.0 (langchain 0.3) |
| R3 | כל משתמש מחובר יכול לגשת לקבצי סריקה של כל פרויקט, אם הוא יודע את הנתיב | בינוני | משתמשים פנימיים בלבד, Audit | הרשאה לפי פרויקט בשלב 2 (Multi-tenancy) |
| R4 | Images מוכנים מ-registry של צד שלישי (Supply Chain) | בינוני | גרסה נעולה, סריקת Trivy שבועית | אפשרות `--from-source` לבנייה עצמית |
| R5 | הריפו ציבורי | נמוך | אין בו סודות, ו-gitleaks רץ ב-CI | להעביר לריפו פרטי לפני שמוסיפים קוד קנייני (שלב 3) |

## 6. סריקות אבטחה אוטומטיות (CI)

`security-scan.yml` רץ בכל Push, בכל PR ופעם בשבוע:

| בדיקה | כלי | מה נבדק |
|---|---|---|
| סודות בקוד | gitleaks | מפתחות, סיסמאות, טוקנים |
| SAST | Semgrep (Django, Python, Dockerfile) | חולשות בקוד |
| תלויות | pip-audit | CVEs בחבילות Python |
| תשתית כקוד | Trivy config | הגדרות שגויות ב-Dockerfile וב-Compose |
| Images | Trivy image | CVEs במערכת ההפעלה ובכלים שבתוך ה-Images |

התוצאות מופיעות ב-GitHub תחת Security, Code scanning. Dependabot פותח PRs לעדכון תלויות כל יום ראשון.

## 7. עדכון מ-upstream

```bash
git remote add ng https://github.com/Security-Tools-Alliance/rengine-ng   # פעם אחת
git fetch ng
git merge ng/master          # או תג גרסה, למשל v3.0.0
```

הקבצים שסביר שיהיו בהם קונפליקטים: `rengine.conf`, `docker-compose.yml`, `settings.py`, `urls.py` ו-`.env-dist`. ההקשחות שלנו מתועדות בטבלה בסעיף 1.

## 8. נוהל סריקה מול לקוח

לפני כל סריקה:
1. **כתב הרשאה חתום** שכולל Scope (דומיינים, IP), חלון זמנים, סוג בדיקה (Passive או Active), איש קשר לחירום ו-IP המקור של מכונת הסריקה.
2. **אימות בעלות** על הנכסים. לא סורקים נכסים של צד שלישי (SaaS, CDN) בלי אישור מהספק.
3. הגדרת **Out of Scope** בפרויקט לפי כתב ההרשאה.
4. בסביבות Production מתחילים ב-Passive, ועוברים ל-Active רק באישור.

אחרי הסריקה:
- הדוח נמסר בערוץ מוצפן.
- מחיקת תוצאות לפי ה-DPA או ההסכם (מומלץ 90 יום מסיום ההתקשרות).
- תוצאות Recon כוללות מידע אישי, ולכן CYBEROOT היא מעבד מידע (Processor) ונדרש DPA מול הלקוח.

## 9. מיפוי רגולטורי

| דרישה | בקרה |
|---|---|
| חוק המחשבים, התשנ"ה-1995 | כתב הרשאה חתום לפני כל סריקה |
| תקנות הגנת הפרטיות (אבטחת מידע), 2017 | הצפנה, בקרת גישה, גיבוי, ניהול חולשות |
| GDPR סעיפים 28 ו-32 | DPA, מדיניות שמירה ומחיקה, אבטחה טכנית |
| ISO 27001 A.8.8, A.8.5, A.5.16, A.8.13, A.8.25-29 | ניהול חולשות, אימות, זהויות, גיבוי, פיתוח מאובטח |
| SOC 2 CC6.1, CC7.1, CC8.1, A1.2 | בקרת גישה, זיהוי חולשות, ניהול שינויים, גיבוי |

## 10. תפעול

```bash
make logs                                     # לוגים
make restart                                  # הפעלה מחדש
make down && make up                          # הורדה והעלאה
sudo /usr/local/sbin/rengine-backup           # גיבוי ידני
sudo /usr/local/sbin/rengine-update-templates # עדכון תבניות nuclei
```
