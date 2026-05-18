"""
Household Duty Bot v2
- Soat 06:00 — kunlik eslatma
- Soat 23:59 — jarima tekshiruvi
- Admin panel: fine va shift edit qilish (inline keyboard orqali)
"""

import json
import logging
from datetime import datetime, time
from pathlib import Path

from telegram import Update, InlineKeyboardButton, InlineKeyboardMarkup
from telegram.ext import (
    Application,
    CommandHandler,
    CallbackQueryHandler,
    MessageHandler,
    filters,
    ContextTypes,
)

logging.basicConfig(
    format="%(asctime)s - %(name)s - %(levelname)s - %(message)s",
    level=logging.INFO,
)
logger = logging.getLogger(__name__)

# ══════════════════════════════════════════════
#  SOZLAMALAR — faqat shu qismni o'zgartiring
# ══════════════════════════════════════════════
BOT_TOKEN      = "8291983254:AAH_hCPECaxTdK0jgN7gVbWgy5WIQeQ4ehk"
GROUP_CHAT_ID  = -5173262126
FINE_AMOUNT    = 10
REMINDER_TIME  = time(6, 0)      # 06:00 ertalab
DEADLINE_TIME  = time(23, 59)    # 23:59 kechasi
DATA_FILE      = "data.json"
ADMIN_IDS      = [807221149]     # Sizning Telegram ID ingiz
# ══════════════════════════════════════════════

WEEKDAY_NAMES = ["Dushanba","Seshanba","Chorshanba","Payshanba","Juma","Shanba","Yakshanba"]
WEEKDAY_SHORT = ["Du","Se","Ch","Pa","Ju","Sh","Ya"]

DEFAULT_DATA = {
    "fines": {},
    "done_today": {},
    "done_dates": [],
    "schedule": {
        "0": [{"name": "Ali",    "telegram_id": 111111111}],
        "1": [{"name": "Nodira", "telegram_id": 222222222}],
        "2": [{"name": "Jasur",  "telegram_id": 333333333}],
        "3": [{"name": "Malika", "telegram_id": 444444444}],
        "4": [{"name": "Ali",    "telegram_id": 111111111}],
        "5": [{"name": "Nodira", "telegram_id": 222222222}],
        "6": [{"name": "Jasur",  "telegram_id": 333333333}],
    },
    "members": {
        "111111111": "Ali",
        "222222222": "Nodira",
        "333333333": "Jasur",
        "444444444": "Malika",
    }
}


# ──────────────────────────────────────────────
#  Ma'lumotlar
# ──────────────────────────────────────────────

def load_data() -> dict:
    if Path(DATA_FILE).exists():
        with open(DATA_FILE, "r", encoding="utf-8") as f:
            d = json.load(f)
        if "schedule" not in d:
            d["schedule"] = DEFAULT_DATA["schedule"]
        if "members" not in d:
            d["members"] = DEFAULT_DATA["members"]
        return d
    save_data(DEFAULT_DATA)
    return DEFAULT_DATA.copy()


def save_data(data: dict):
    with open(DATA_FILE, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


def today_str() -> str:
    return datetime.now().strftime("%Y-%m-%d")


def get_today_workers(data: dict = None) -> list:
    if data is None:
        data = load_data()
    wd = str(datetime.now().weekday())
    return data["schedule"].get(wd, [])


def is_admin(user_id: int) -> bool:
    return user_id in ADMIN_IDS


# ──────────────────────────────────────────────
#  Avtomatik ishlar
# ──────────────────────────────────────────────

async def send_daily_reminder(context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    workers = get_today_workers(data)
    if not workers:
        return
    data["done_today"] = {}
    save_data(data)
    mentions = " ".join(
        f'<a href="tg://user?id={w["telegram_id"]}">{w["name"]}</a>'
        for w in workers
    )
    await context.bot.send_message(
        chat_id=GROUP_CHAT_ID,
        text=(
            f"🌅 <b>Xayrli tong! Bugungi navbat:</b>\n\n"
            f"👤 {mentions}\n\n"
            f"✅ Ishni bajargach guruhga <b>DONE</b> yozing.\n"
            f"⚠️ Soat 23:59 gacha bajarmasangiz — <b>${FINE_AMOUNT} jarima!</b>"
        ),
        parse_mode="HTML",
    )
    logger.info("Kunlik eslatma yuborildi")


async def check_and_fine(context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    workers = get_today_workers(data)
    if not workers:
        return
    today = today_str()
    done_list = data.get("done_today", {})
    fined = []
    for w in workers:
        uid = str(w["telegram_id"])
        if uid not in done_list or done_list[uid].get("date") != today:
            if uid not in data["fines"]:
                data["fines"][uid] = {"name": w["name"], "total": 0, "history": []}
            data["fines"][uid]["name"] = w["name"]
            data["fines"][uid]["total"] += FINE_AMOUNT
            data["fines"][uid]["history"].append({
                "date": today, "amount": FINE_AMOUNT, "reason": "Shift bajarilmadi"
            })
            fined.append(w)
    save_data(data)
    if fined:
        mentions = " ".join(
            f'<a href="tg://user?id={w["telegram_id"]}">{w["name"]}</a>'
            for w in fined
        )
        await context.bot.send_message(
            chat_id=GROUP_CHAT_ID,
            text=(
                f"⛔ <b>Jarima!</b>\n\n"
                f"{mentions} — shift bajarilmadi.\n"
                f"💸 Har biriga <b>${FINE_AMOUNT}</b> jarima yozildi.\n"
                f"📊 /fines"
            ),
            parse_mode="HTML",
        )
    else:
        await context.bot.send_message(
            chat_id=GROUP_CHAT_ID,
            text="🎉 <b>Zo'r!</b> Bugun hamma shiftni bajardi. Jarimalar yo'q!",
            parse_mode="HTML",
        )


# ──────────────────────────────────────────────
#  DONE handler
# ──────────────────────────────────────────────

async def handle_done(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not update.message:
        return
    text = (update.message.text or "").strip().lower()
    if text not in ["done", "bajarildi", "готово"]:
        return
    user  = update.message.from_user
    uid   = str(user.id)
    today = today_str()
    data  = load_data()
    workers = get_today_workers(data)
    worker_ids = [str(w["telegram_id"]) for w in workers]
    if uid not in worker_ids:
        await update.message.reply_text("ℹ️ Bugun sening shifting emas. Rahmat! 😊")
        return
    done_list = data.get("done_today", {})
    if uid in done_list and done_list[uid].get("date") == today:
        await update.message.reply_text("✅ Sen allaqachon DONE deb belgilading!")
        return
    now_time = datetime.now().strftime("%H:%M")
    data["done_today"][uid] = {
        "date": today, "time": now_time,
        "name": user.first_name or user.username or "Noma'lum",
    }
    save_data(data)
    name = user.first_name or user.username or "Noma'lum"
    await update.message.reply_text(
        f"🎉 <b>{name}</b> — shift bajarildi! ✅\nVaqt: {now_time}",
        parse_mode="HTML",
    )


# ──────────────────────────────────────────────
#  Oddiy komandalar
# ──────────────────────────────────────────────

async def cmd_start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    adm = is_admin(update.effective_user.id)
    admin_txt = (
        "\n\n🔧 <b>Admin:</b>\n"
        "/admin — boshqaruv paneli\n"
        "/editfine — jarimalar tahrir\n"
        "/editshift — jadval tahrir\n"
        "/remind — eslatma yuborish"
    ) if adm else ""
    await update.message.reply_text(
        "🏠 <b>Household Duty Bot v2</b>\n\n"
        "/today — bugungi shift\n"
        "/fines — jarimalar\n"
        "/myfines — mening jarimalarim\n"
        "/schedule — haftalik jadval\n"
        "/done — shift bajarildi" + admin_txt,
        parse_mode="HTML",
    )


async def cmd_today(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    workers = get_today_workers(data)
    today = today_str()
    done_list = data.get("done_today", {})
    if not workers:
        await update.message.reply_text("📅 Bugun shift belgilanmagan.")
        return
    lines = []
    for w in workers:
        uid = str(w["telegram_id"])
        if uid in done_list and done_list[uid].get("date") == today:
            lines.append(f"✅ {w['name']} — bajarildi ({done_list[uid]['time']})")
        else:
            lines.append(f"⏳ {w['name']} — kutilmoqda")
    day = WEEKDAY_NAMES[datetime.now().weekday()]
    await update.message.reply_text(
        f"📅 <b>Bugun ({day}, {today})</b>\n\n" + "\n".join(lines),
        parse_mode="HTML",
    )


async def cmd_fines(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    fines = {uid: v for uid, v in data.get("fines", {}).items() if v["total"] > 0}
    if not fines:
        await update.message.reply_text("✅ Hech kimda jarima yo'q!")
        return
    total_all = 0
    lines = []
    for uid, info in sorted(fines.items(), key=lambda x: -x[1]["total"]):
        lines.append(f"👤 <b>{info['name']}</b>: ${info['total']}")
        total_all += info["total"]
    await update.message.reply_text(
        "💸 <b>Jarimalar ro'yxati</b>\n\n"
        + "\n".join(lines)
        + f"\n\n📊 Umumiy: <b>${total_all}</b>",
        parse_mode="HTML",
    )


async def cmd_myfines(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    uid  = str(update.effective_user.id)
    fines = data.get("fines", {})
    if uid not in fines or fines[uid]["total"] == 0:
        await update.message.reply_text("✅ Senda jarima yo'q!")
        return
    info = fines[uid]
    hist = "\n".join(
        f"  • {h['date']}: ${h['amount']} — {h['reason']}"
        for h in info.get("history", [])[-5:]
    )
    await update.message.reply_text(
        f"💸 <b>Sening jarimolaring</b>\n\nJami: <b>${info['total']}</b>\n\nSo'nggi 5 ta:\n{hist}",
        parse_mode="HTML",
    )


async def cmd_schedule(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    today_wd = str(datetime.now().weekday())
    lines = []
    for i in range(7):
        ws = data["schedule"].get(str(i), [])
        marker = "📍 " if str(i) == today_wd else "    "
        names = ", ".join(w["name"] for w in ws) if ws else "—"
        lines.append(f"{marker}<b>{WEEKDAY_NAMES[i]}</b>: {names}")
    await update.message.reply_text(
        "📅 <b>Haftalik jadval</b>\n\n" + "\n".join(lines),
        parse_mode="HTML",
    )


async def cmd_done_cmd(update: Update, context: ContextTypes.DEFAULT_TYPE):
    update.message.text = "done"
    await handle_done(update, context)


async def cmd_remind(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not is_admin(update.effective_user.id):
        await update.message.reply_text("❌ Faqat admin uchun!")
        return
    await send_daily_reminder(context)
    await update.message.reply_text("✅ Eslatma yuborildi.")


# ══════════════════════════════════════════════
#  ADMIN PANEL
# ══════════════════════════════════════════════

def admin_main_kb():
    return InlineKeyboardMarkup([
        [InlineKeyboardButton("💸 Jarimalar",     callback_data="adm:fines"),
         InlineKeyboardButton("📅 Jadval",        callback_data="adm:schedule")],
        [InlineKeyboardButton("📢 Eslatma yuborish", callback_data="adm:remind")],
        [InlineKeyboardButton("📊 Bugun holati",  callback_data="adm:today")],
    ])


async def cmd_admin(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not is_admin(update.effective_user.id):
        await update.message.reply_text("❌ Faqat admin uchun!")
        return
    await update.message.reply_text(
        "🔧 <b>Admin paneli</b>\n\nNimani boshqarmoqchisiz?",
        reply_markup=admin_main_kb(),
        parse_mode="HTML",
    )


# ──────────────────────────────────────────────
#  FINE EDIT komanda
# ──────────────────────────────────────────────

async def cmd_editfine(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not is_admin(update.effective_user.id):
        await update.message.reply_text("❌ Faqat admin uchun!")
        return
    data = load_data()
    kb, lines = _fines_kb_and_lines(data)
    await update.message.reply_text(
        "💸 <b>Jarimalar boshqaruvi</b>\n\n" + "\n".join(lines) + "\n\nKimni tahrirlash?",
        reply_markup=InlineKeyboardMarkup(kb),
        parse_mode="HTML",
    )


def _fines_kb_and_lines(data):
    members = data.get("members", {})
    fines   = data.get("fines", {})
    lines = []
    kb = []
    for uid, name in members.items():
        total = fines.get(uid, {}).get("total", 0)
        lines.append(f"👤 <b>{name}</b>: ${total}")
        kb.append([InlineKeyboardButton(f"{name} — ${total}", callback_data=f"fine:user:{uid}")])
    return kb, lines


# ──────────────────────────────────────────────
#  SHIFT EDIT komanda
# ──────────────────────────────────────────────

async def cmd_editshift(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not is_admin(update.effective_user.id):
        await update.message.reply_text("❌ Faqat admin uchun!")
        return
    data = load_data()
    kb = _schedule_kb(data)
    await update.message.reply_text(
        "📅 <b>Jadval boshqaruvi</b>\n\nQaysi kunni tahrirlash?",
        reply_markup=InlineKeyboardMarkup(kb),
        parse_mode="HTML",
    )


def _schedule_kb(data):
    today_wd = str(datetime.now().weekday())
    kb = []
    for i in range(7):
        ws = data["schedule"].get(str(i), [])
        names = ", ".join(w["name"] for w in ws) if ws else "—"
        marker = "📍 " if str(i) == today_wd else ""
        kb.append([InlineKeyboardButton(
            f"{marker}{WEEKDAY_NAMES[i]}: {names}",
            callback_data=f"shift:day:{i}"
        )])
    kb.append([InlineKeyboardButton("👥 A'zolar", callback_data="shift:members")])
    return kb


# ──────────────────────────────────────────────
#  Callback dispatcher
# ──────────────────────────────────────────────

async def on_callback(update: Update, context: ContextTypes.DEFAULT_TYPE):
    q = update.callback_query
    await q.answer()
    if not is_admin(q.from_user.id):
        await q.answer("❌ Faqat admin!", show_alert=True)
        return

    d = q.data
    data = load_data()

    # ── ADM callbacks ───────────────────────────
    if d == "adm:back":
        await q.edit_message_text(
            "🔧 <b>Admin paneli</b>",
            reply_markup=admin_main_kb(),
            parse_mode="HTML",
        )
        return

    if d == "adm:remind":
        await send_daily_reminder(context)
        await q.edit_message_text("✅ Eslatma yuborildi!",
                                   reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("🔙 Orqaga", callback_data="adm:back")]]))
        return

    if d == "adm:today":
        workers = get_today_workers(data)
        today = today_str()
        done_list = data.get("done_today", {})
        day = WEEKDAY_NAMES[datetime.now().weekday()]
        if not workers:
            text = f"📅 {day} — shift yo'q."
        else:
            lines = []
            for w in workers:
                uid = str(w["telegram_id"])
                if uid in done_list and done_list[uid].get("date") == today:
                    lines.append(f"✅ {w['name']} ({done_list[uid]['time']})")
                else:
                    lines.append(f"⏳ {w['name']}")
            text = f"📅 <b>Bugun ({day})</b>\n\n" + "\n".join(lines)
        await q.edit_message_text(text, parse_mode="HTML",
                                   reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("🔙 Orqaga", callback_data="adm:back")]]))
        return

    if d == "adm:fines":
        kb, lines = _fines_kb_and_lines(data)
        kb.append([InlineKeyboardButton("🔙 Orqaga", callback_data="adm:back")])
        await q.edit_message_text(
            "💸 <b>Jarimalar boshqaruvi</b>\n\n" + "\n".join(lines) + "\n\nKimni tahrirlash?",
            reply_markup=InlineKeyboardMarkup(kb),
            parse_mode="HTML",
        )
        return

    if d == "adm:schedule":
        kb = _schedule_kb(data)
        kb.append([InlineKeyboardButton("🔙 Orqaga", callback_data="adm:back")])
        await q.edit_message_text(
            "📅 <b>Jadval boshqaruvi</b>\n\nQaysi kunni tahrirlash?",
            reply_markup=InlineKeyboardMarkup(kb),
            parse_mode="HTML",
        )
        return

    # ── FINE callbacks ──────────────────────────
    if d.startswith("fine:"):
        parts = d.split(":")

        if parts[1] == "user":
            uid  = parts[2]
            name = data["members"].get(uid, data.get("fines", {}).get(uid, {}).get("name", "Noma'lum"))
            total = data.get("fines", {}).get(uid, {}).get("total", 0)
            hist  = data.get("fines", {}).get(uid, {}).get("history", [])
            hist_txt = "\n".join(f"  • {h['date']}: ${h['amount']}" for h in hist[-5:]) or "  —"
            context.user_data["fine_uid"]  = uid
            context.user_data["fine_name"] = name
            kb = [
                [InlineKeyboardButton("➕ Qo'shish",    callback_data=f"fine:add:{uid}"),
                 InlineKeyboardButton("➖ Kamaytirish", callback_data=f"fine:sub:{uid}")],
                [InlineKeyboardButton("✏️ Aniq summa o'rnatish", callback_data=f"fine:set:{uid}")],
                [InlineKeyboardButton("🗑 0 ga tushirish",       callback_data=f"fine:clr:{uid}")],
                [InlineKeyboardButton("🔙 Orqaga", callback_data="adm:fines")],
            ]
            await q.edit_message_text(
                f"👤 <b>{name}</b>\n💸 Joriy jarima: <b>${total}</b>\n\nSo'nggi:\n{hist_txt}\n\nNima qilish?",
                reply_markup=InlineKeyboardMarkup(kb),
                parse_mode="HTML",
            )
            return

        if parts[1] == "clr":
            uid  = parts[2]
            name = data["members"].get(uid, "Noma'lum")
            if uid in data["fines"]:
                data["fines"][uid]["total"] = 0
                data["fines"][uid]["history"].append({
                    "date": today_str(), "amount": 0, "reason": "Admin tozaladi"
                })
            save_data(data)
            await q.edit_message_text(
                f"✅ <b>{name}</b> ning jarimasi tozalandi.",
                reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("🔙 Orqaga", callback_data="adm:fines")]]),
                parse_mode="HTML",
            )
            return

        if parts[1] in ("add", "sub", "set"):
            uid    = parts[2]
            action = parts[1]
            name   = data["members"].get(uid, "Noma'lum")
            context.user_data["fine_uid"]            = uid
            context.user_data["fine_name"]           = name
            context.user_data["fine_action"]         = action
            context.user_data["awaiting_fine_amount"] = True
            prompts = {
                "add": f"➕ <b>{name}</b> ga qancha qo'shish? Summa yozing:",
                "sub": f"➖ <b>{name}</b> dan qancha kamaytirish? Summa yozing:",
                "set": f"✏️ <b>{name}</b> ning jarimasi necha bo'lsin? Yozing:",
            }
            await q.edit_message_text(prompts[action], parse_mode="HTML")
            return

    # ── SHIFT callbacks ─────────────────────────
    if d.startswith("shift:"):
        parts = d.split(":")

        if parts[1] == "members":
            members = data.get("members", {})
            lines = [f"• {name} (ID: {uid})" for uid, name in members.items()] or ["—"]
            kb = [
                [InlineKeyboardButton("➕ A'zo qo'shish",  callback_data="shift:addmember"),
                 InlineKeyboardButton("➖ A'zo o'chirish", callback_data="shift:delmember")],
                [InlineKeyboardButton("🔙 Orqaga", callback_data="adm:schedule")],
            ]
            await q.edit_message_text(
                "👥 <b>A'zolar</b>\n\n" + "\n".join(lines),
                reply_markup=InlineKeyboardMarkup(kb),
                parse_mode="HTML",
            )
            return

        if parts[1] == "addmember":
            context.user_data["awaiting"] = "member_name"
            await q.edit_message_text("➕ Yangi a'zoning <b>ismini</b> yozing:", parse_mode="HTML")
            return

        if parts[1] == "delmember":
            members = data.get("members", {})
            if not members:
                await q.edit_message_text("A'zolar yo'q.")
                return
            kb = [[InlineKeyboardButton(name, callback_data=f"shift:delmbr:{uid}")]
                  for uid, name in members.items()]
            kb.append([InlineKeyboardButton("🔙 Orqaga", callback_data="shift:members")])
            await q.edit_message_text("O'chirmoqchi bo'lgan a'zoni tanlang:",
                                       reply_markup=InlineKeyboardMarkup(kb))
            return

        if parts[1] == "delmbr":
            uid  = parts[2]
            name = data["members"].pop(uid, "Noma'lum")
            for wd in data["schedule"]:
                data["schedule"][wd] = [w for w in data["schedule"][wd] if str(w["telegram_id"]) != uid]
            save_data(data)
            await q.edit_message_text(
                f"✅ <b>{name}</b> o'chirildi.",
                reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("🔙 A'zolarga qaytish", callback_data="shift:members")]]),
                parse_mode="HTML",
            )
            return

        if parts[1] == "day":
            wd = parts[2]
            workers = data["schedule"].get(wd, [])
            day_name = WEEKDAY_NAMES[int(wd)]
            names_txt = "\n".join(f"  • {w['name']}" for w in workers) or "  — (bo'sh)"
            members = data.get("members", {})
            current_ids = {str(w["telegram_id"]) for w in workers}
            available = {uid: name for uid, name in members.items() if uid not in current_ids}
            context.user_data["shift_wd"] = wd
            kb = []
            if available:
                row = []
                for uid, name in available.items():
                    row.append(InlineKeyboardButton(f"➕ {name}", callback_data=f"shift:addp:{wd}:{uid}"))
                for i in range(0, len(row), 2):
                    kb.append(row[i:i+2])
            if workers:
                kb.append([InlineKeyboardButton("➖ Olib tashlash", callback_data=f"shift:rmday:{wd}")])
            kb.append([InlineKeyboardButton("🔙 Jadvallarga", callback_data="adm:schedule")])
            await q.edit_message_text(
                f"📅 <b>{day_name}</b>\n\nJoriy:\n{names_txt}\n\nA'zo qo'shing yoki olib tashlang:",
                reply_markup=InlineKeyboardMarkup(kb),
                parse_mode="HTML",
            )
            return

        if parts[1] == "addp":
            wd, uid = parts[2], parts[3]
            name = data["members"].get(uid, "Noma'lum")
            workers = data["schedule"].get(wd, [])
            if not any(str(w["telegram_id"]) == uid for w in workers):
                workers.append({"name": name, "telegram_id": int(uid)})
            data["schedule"][wd] = workers
            save_data(data)
            await q.edit_message_text(
                f"✅ <b>{name}</b> — {WEEKDAY_NAMES[int(wd)]} ga qo'shildi!",
                reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("📅 Jadvallarga", callback_data="adm:schedule")]]),
                parse_mode="HTML",
            )
            return

        if parts[1] == "rmday":
            wd = parts[2]
            workers = data["schedule"].get(wd, [])
            kb = [[InlineKeyboardButton(w["name"], callback_data=f"shift:rmp:{wd}:{w['telegram_id']}")]
                  for w in workers]
            kb.append([InlineKeyboardButton("🔙 Orqaga", callback_data=f"shift:day:{wd}")])
            await q.edit_message_text(
                f"➖ {WEEKDAY_NAMES[int(wd)]} dan kim olib tashlansin?",
                reply_markup=InlineKeyboardMarkup(kb),
            )
            return

        if parts[1] == "rmp":
            wd, tid = parts[2], parts[3]
            name = next((w["name"] for w in data["schedule"].get(wd, []) if str(w["telegram_id"]) == tid), "Noma'lum")
            data["schedule"][wd] = [w for w in data["schedule"].get(wd, []) if str(w["telegram_id"]) != tid]
            save_data(data)
            await q.edit_message_text(
                f"✅ <b>{name}</b> — {WEEKDAY_NAMES[int(wd)]} dan olib tashlandi.",
                reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("📅 Jadvallarga", callback_data="adm:schedule")]]),
                parse_mode="HTML",
            )
            return


# ──────────────────────────────────────────────
#  Matn handler (fine amount + a'zo qo'shish + DONE)
# ──────────────────────────────────────────────

async def handle_text(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not update.message:
        return
    text = (update.message.text or "").strip()
    uid  = update.effective_user.id

    # Admin: jarima summasi kutilayotgan
    if is_admin(uid) and context.user_data.get("awaiting_fine_amount"):
        try:
            amount = float(text)
            if amount < 0:
                raise ValueError
        except ValueError:
            await update.message.reply_text("❌ Musbat son yozing (masalan: 15)")
            return
        context.user_data["awaiting_fine_amount"] = False
        fuid   = context.user_data.get("fine_uid")
        fname  = context.user_data.get("fine_name", "Noma'lum")
        action = context.user_data.get("fine_action")
        data   = load_data()
        if fuid not in data["fines"]:
            data["fines"][fuid] = {"name": fname, "total": 0, "history": []}
        old = data["fines"][fuid]["total"]
        reasons = {"add": f"Admin qo'shdi (+${amount})",
                   "sub": f"Admin kamaydi (-${amount})",
                   "set": f"Admin o'rnatdi (${amount})"}
        if action == "add":
            data["fines"][fuid]["total"] = old + amount
        elif action == "sub":
            data["fines"][fuid]["total"] = max(0, old - amount)
        elif action == "set":
            data["fines"][fuid]["total"] = amount
        data["fines"][fuid]["history"].append({
            "date": today_str(), "amount": amount, "reason": reasons.get(action, "")
        })
        data["fines"][fuid]["name"] = fname
        new = data["fines"][fuid]["total"]
        save_data(data)
        await update.message.reply_text(
            f"✅ <b>{fname}</b>\n${old} → <b>${new}</b>\n\n/editfine — yana tahrirlash",
            parse_mode="HTML",
        )
        return

    # Admin: a'zo ismi kutilayotgan
    if is_admin(uid) and context.user_data.get("awaiting") == "member_name":
        if not text:
            await update.message.reply_text("❌ Ism bo'sh bo'lmasin.")
            return
        context.user_data["new_member_name"] = text
        context.user_data["awaiting"] = "member_id"
        await update.message.reply_text(
            f"✅ Ism: <b>{text}</b>\n\nEndi <b>{text}</b> ning <b>Telegram ID</b>sini yozing:\n"
            f"(ID ni bilmasangiz, u kishi @userinfobot ga yozsin)",
            parse_mode="HTML",
        )
        return

    # Admin: a'zo ID kutilayotgan
    if is_admin(uid) and context.user_data.get("awaiting") == "member_id":
        try:
            tid = int(text)
        except ValueError:
            await update.message.reply_text("❌ Telegram ID faqat raqam bo'ladi.")
            return
        name = context.user_data.pop("new_member_name", "Noma'lum")
        context.user_data.pop("awaiting", None)
        data = load_data()
        data["members"][str(tid)] = name
        if str(tid) not in data["fines"]:
            data["fines"][str(tid)] = {"name": name, "total": 0, "history": []}
        save_data(data)
        await update.message.reply_text(
            f"✅ <b>{name}</b> (ID: {tid}) a'zolarga qo'shildi!\n"
            f"Jadvalga qo'shish: /editshift",
            parse_mode="HTML",
        )
        return

    # DONE tekshiruvi
    await handle_done(update, context)


# ──────────────────────────────────────────────
#  main()
# ──────────────────────────────────────────────

def main():
    app = Application.builder().token(BOT_TOKEN).build()

    app.add_handler(CommandHandler("start",     cmd_start))
    app.add_handler(CommandHandler("today",     cmd_today))
    app.add_handler(CommandHandler("fines",     cmd_fines))
    app.add_handler(CommandHandler("myfines",   cmd_myfines))
    app.add_handler(CommandHandler("schedule",  cmd_schedule))
    app.add_handler(CommandHandler("done",      cmd_done_cmd))
    app.add_handler(CommandHandler("remind",    cmd_remind))
    app.add_handler(CommandHandler("admin",     cmd_admin))
    app.add_handler(CommandHandler("editfine",  cmd_editfine))
    app.add_handler(CommandHandler("editshift", cmd_editshift))

    app.add_handler(CallbackQueryHandler(on_callback))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle_text))

    jq = app.job_queue
    jq.run_daily(send_daily_reminder, time=REMINDER_TIME, name="reminder")
    jq.run_daily(check_and_fine,      time=DEADLINE_TIME, name="fine_check")

    logger.info("✅ Bot ishga tushdi! (v2)")
    app.run_polling(allowed_updates=Update.ALL_TYPES)


if __name__ == "__main__":
    main()
