"""
Household Duty Bot v3
- Sanaga qarab ketma-ket navbat (hafta kuniga emas)
- Telegram ID shart emas, faqat ismlar
- Guruhda istalgan kishi DONE yozsa bo'ladi
- Admin bot orqali a'zolarni edit qila oladi
"""

import json
import logging
from datetime import datetime, date, time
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
#  SOZLAMALAR
# ══════════════════════════════════════════════
BOT_TOKEN     = "8291983254:AAH_hCPECaxTdK0jgN7gVbWgy5WIQeQ4ehk"
GROUP_CHAT_ID = -5173262126
FINE_AMOUNT   = 10
REMINDER_TIME = time(6, 0)    # 06:00 ertalab
DEADLINE_TIME = time(23, 59)  # 23:59 kechasi
DATA_FILE     = "data.json"
ADMIN_IDS     = [807221149]   # Sizning Telegram ID ingiz
# ══════════════════════════════════════════════

DEFAULT_DATA = {
    "members": [
        "Zizzy", "Shohjahon", "Iskandar", "Isfandiyor", "Azizbek",
        "Jahongir", "Ozodbek", "Ilhomjon", "Boburbek", "Murodjon"
    ],
    "start_date": "2026-05-18",   # Birinchi navbat boshlanish sanasi
    "fines": {},                   # {name: {total, history}}
    "done_today": {},              # {date: {done: bool, who: str, time: str}}
}


# ──────────────────────────────────────────────
#  Ma'lumotlar
# ──────────────────────────────────────────────

def load_data() -> dict:
    if Path(DATA_FILE).exists():
        with open(DATA_FILE, "r", encoding="utf-8") as f:
            d = json.load(f)
        for key in DEFAULT_DATA:
            if key not in d:
                d[key] = DEFAULT_DATA[key]
        return d
    save_data(DEFAULT_DATA.copy())
    return DEFAULT_DATA.copy()


def save_data(data: dict):
    with open(DATA_FILE, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


def today_str() -> str:
    return date.today().isoformat()


def get_today_worker(data: dict = None) -> str:
    """Bugungi navbatchi ismini qaytaradi"""
    if data is None:
        data = load_data()
    members = data["members"]
    if not members:
        return None
    start = date.fromisoformat(data["start_date"])
    today = date.today()
    days_passed = (today - start).days
    index = days_passed % len(members)
    return members[index]


def get_worker_for_date(data: dict, target_date: date) -> str:
    members = data["members"]
    if not members:
        return None
    start = date.fromisoformat(data["start_date"])
    days_passed = (target_date - start).days
    index = days_passed % len(members)
    return members[index]


def is_admin(user_id: int) -> bool:
    return user_id in ADMIN_IDS


def is_done_today(data: dict) -> dict:
    return data.get("done_today", {}).get(today_str(), {})


# ──────────────────────────────────────────────
#  Avtomatik ishlar
# ──────────────────────────────────────────────

async def send_daily_reminder(context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    worker = get_today_worker(data)
    if not worker:
        return
    await context.bot.send_message(
        chat_id=GROUP_CHAT_ID,
        text=(
            f"🌅 <b>Xayrli tong!</b>\n\n"
            f"🧹 Bugungi navbat: <b>{worker}</b>\n\n"
            f"✅ Ishni bajargach guruhga <b>DONE</b> yozing.\n"
            f"⚠️ Soat 23:59 gacha bajarilmasa — <b>${FINE_AMOUNT} jarima!</b>"
        ),
        parse_mode="HTML",
    )
    logger.info(f"Eslatma yuborildi: {worker}")


async def check_and_fine(context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    worker = get_today_worker(data)
    if not worker:
        return
    done = is_done_today(data)
    if done.get("done"):
        await context.bot.send_message(
            chat_id=GROUP_CHAT_ID,
            text=f"🎉 <b>Zo'r!</b> Bugun <b>{worker}</b> shiftni bajardi. Jarima yo'q!",
            parse_mode="HTML",
        )
    else:
        if worker not in data["fines"]:
            data["fines"][worker] = {"total": 0, "history": []}
        data["fines"][worker]["total"] += FINE_AMOUNT
        data["fines"][worker]["history"].append({
            "date": today_str(),
            "amount": FINE_AMOUNT,
            "reason": "Shift bajarilmadi"
        })
        save_data(data)
        await context.bot.send_message(
            chat_id=GROUP_CHAT_ID,
            text=(
                f"⛔ <b>Jarima!</b>\n\n"
                f"<b>{worker}</b> bugun shift bajarilmadi.\n"
                f"💸 <b>${FINE_AMOUNT}</b> jarima yozildi.\n"
                f"📊 /fines"
            ),
            parse_mode="HTML",
        )


# ──────────────────────────────────────────────
#  DONE handler — istalgan kishi yoza oladi
# ──────────────────────────────────────────────

async def handle_done(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not update.message:
        return
    text = (update.message.text or "").strip().lower()
    if text not in ["done", "bajarildi", "готово"]:
        return

    data = load_data()
    today = today_str()
    done_info = data.get("done_today", {}).get(today, {})

    if done_info.get("done"):
        worker = get_today_worker(data)
        await update.message.reply_text(
            f"✅ Bugun allaqachon DONE belgilangan!\n"
            f"🧹 Navbatchi: <b>{worker}</b>\n"
            f"⏰ Vaqt: {done_info.get('time', '—')}",
            parse_mode="HTML",
        )
        return

    worker = get_today_worker(data)
    who = update.message.from_user.first_name or update.message.from_user.username or "Noma'lum"
    now_time = datetime.now().strftime("%H:%M")

    if "done_today" not in data:
        data["done_today"] = {}
    data["done_today"][today] = {
        "done": True,
        "worker": worker,
        "who": who,
        "time": now_time,
    }
    save_data(data)

    await update.message.reply_text(
        f"🎉 <b>DONE!</b> Shift bajarildi!\n\n"
        f"🧹 Navbatchi: <b>{worker}</b>\n"
        f"👤 Belgilagan: <b>{who}</b>\n"
        f"⏰ Vaqt: {now_time}",
        parse_mode="HTML",
    )


# ──────────────────────────────────────────────
#  Oddiy komandalar
# ──────────────────────────────────────────────

async def cmd_start(update: Update, context: ContextTypes.DEFAULT_TYPE):
    adm = is_admin(update.effective_user.id)
    admin_txt = (
        "\n\n🔧 <b>Admin:</b>\n"
        "/admin — boshqaruv paneli"
    ) if adm else ""
    await update.message.reply_text(
        "🏠 <b>Household Duty Bot</b>\n\n"
        "/today — bugungi navbat\n"
        "/schedule — kelgusi 7 kun jadval\n"
        "/fines — jarimalar\n"
        "/myfines [ism] — birovning jarimasi\n"
        "DONE — bugungi shiftni bajarildi belgilash"
        + admin_txt,
        parse_mode="HTML",
    )


async def cmd_today(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    worker = get_today_worker(data)
    today = today_str()
    done_info = data.get("done_today", {}).get(today, {})

    if not worker:
        await update.message.reply_text("❌ A'zolar ro'yxati bo'sh.")
        return

    if done_info.get("done"):
        status = f"✅ Bajarildi — {done_info.get('who', '?')} ({done_info.get('time', '')})"
    else:
        status = "⏳ Hali bajarilmadi"

    await update.message.reply_text(
        f"📅 <b>Bugun ({today})</b>\n\n"
        f"🧹 Navbatchi: <b>{worker}</b>\n"
        f"📌 Holat: {status}",
        parse_mode="HTML",
    )


async def cmd_schedule(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    today = date.today()
    lines = []
    for i in range(10):
        target = date.fromordinal(today.toordinal() + i)
        worker = get_worker_for_date(data, target)
        marker = "📍 " if i == 0 else "    "
        label = "Bugun" if i == 0 else ("Ertaga" if i == 1 else target.strftime("%d-%b"))
        lines.append(f"{marker}<b>{label}</b>: {worker}")

    await update.message.reply_text(
        "📅 <b>Kelgusi 10 kun jadval</b>\n\n" + "\n".join(lines),
        parse_mode="HTML",
    )


async def cmd_fines(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    fines = {k: v for k, v in data.get("fines", {}).items() if v["total"] > 0}
    if not fines:
        await update.message.reply_text("✅ Hech kimda jarima yo'q!")
        return
    total_all = 0
    lines = []
    for name, info in sorted(fines.items(), key=lambda x: -x[1]["total"]):
        lines.append(f"👤 <b>{name}</b>: ${info['total']}")
        total_all += info["total"]
    await update.message.reply_text(
        "💸 <b>Jarimalar ro'yxati</b>\n\n"
        + "\n".join(lines)
        + f"\n\n📊 Umumiy: <b>${total_all}</b>",
        parse_mode="HTML",
    )


async def cmd_myfines(update: Update, context: ContextTypes.DEFAULT_TYPE):
    data = load_data()
    # /myfines Zizzy yoki shunchaki /myfines (o'zi uchun — ism bilan)
    if context.args:
        name = " ".join(context.args)
    else:
        name = update.message.from_user.first_name or ""

    fines = data.get("fines", {})
    # Ismni qidirish (katta-kichik harf farqsiz)
    found = None
    for k in fines:
        if k.lower() == name.lower():
            found = k
            break

    if not found or fines[found]["total"] == 0:
        await update.message.reply_text(f"✅ <b>{name}</b> da jarima yo'q!", parse_mode="HTML")
        return

    info = fines[found]
    hist = "\n".join(
        f"  • {h['date']}: ${h['amount']} — {h['reason']}"
        for h in info.get("history", [])[-5:]
    )
    await update.message.reply_text(
        f"💸 <b>{found}</b>\nJami: <b>${info['total']}</b>\n\nSo'nggi:\n{hist}",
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
        [InlineKeyboardButton("👥 A'zolar",       callback_data="adm:members"),
         InlineKeyboardButton("💸 Jarimalar",     callback_data="adm:fines")],
        [InlineKeyboardButton("📢 Eslatma yuborish", callback_data="adm:remind")],
        [InlineKeyboardButton("📅 Bugun holati",  callback_data="adm:today")],
    ])


async def cmd_admin(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not is_admin(update.effective_user.id):
        await update.message.reply_text("❌ Faqat admin uchun!")
        return
    await update.message.reply_text(
        "🔧 <b>Admin paneli</b>",
        reply_markup=admin_main_kb(),
        parse_mode="HTML",
    )


async def on_callback(update: Update, context: ContextTypes.DEFAULT_TYPE):
    q = update.callback_query
    await q.answer()
    if not is_admin(q.from_user.id):
        await q.answer("❌ Faqat admin!", show_alert=True)
        return

    d    = q.data
    data = load_data()

    back_btn = [[InlineKeyboardButton("🔙 Orqaga", callback_data="adm:back")]]

    # ── ADM ────────────────────────────────────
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
                                   reply_markup=InlineKeyboardMarkup(back_btn))
        return

    if d == "adm:today":
        worker = get_today_worker(data)
        today  = today_str()
        done_info = data.get("done_today", {}).get(today, {})
        if done_info.get("done"):
            status = f"✅ Bajarildi — {done_info.get('who')} ({done_info.get('time')})"
        else:
            status = "⏳ Hali bajarilmadi"
        await q.edit_message_text(
            f"📅 <b>Bugun ({today})</b>\n🧹 Navbatchi: <b>{worker}</b>\n📌 {status}",
            parse_mode="HTML",
            reply_markup=InlineKeyboardMarkup(back_btn),
        )
        return

    # ── A'ZOLAR ────────────────────────────────
    if d == "adm:members":
        members = data["members"]
        today_worker = get_today_worker(data)
        lines = []
        for i, name in enumerate(members, 1):
            marker = " 📍" if name == today_worker else ""
            lines.append(f"{i}. {name}{marker}")

        kb = [
            [InlineKeyboardButton("➕ A'zo qo'shish",   callback_data="mbr:add"),
             InlineKeyboardButton("➖ A'zo o'chirish",  callback_data="mbr:del")],
            [InlineKeyboardButton("🔀 Tartibni o'zgartirish", callback_data="mbr:reorder")],
            [InlineKeyboardButton("🔙 Orqaga", callback_data="adm:back")],
        ]
        await q.edit_message_text(
            "👥 <b>A'zolar ro'yxati</b>\n(📍 — bugungi navbatchi)\n\n" + "\n".join(lines),
            reply_markup=InlineKeyboardMarkup(kb),
            parse_mode="HTML",
        )
        return

    if d == "mbr:add":
        context.user_data["awaiting"] = "member_add"
        await q.edit_message_text(
            "➕ Yangi a'zoning <b>ismini</b> yozing:",
            parse_mode="HTML",
        )
        return

    if d == "mbr:del":
        members = data["members"]
        kb = [[InlineKeyboardButton(f"❌ {name}", callback_data=f"mbr:remove:{name}")]
              for name in members]
        kb.append([InlineKeyboardButton("🔙 Orqaga", callback_data="adm:members")])
        await q.edit_message_text(
            "➖ Kim o'chirilsin?",
            reply_markup=InlineKeyboardMarkup(kb),
        )
        return

    if d.startswith("mbr:remove:"):
        name = d.split("mbr:remove:")[1]
        if name in data["members"]:
            data["members"].remove(name)
            save_data(data)
        await q.edit_message_text(
            f"✅ <b>{name}</b> ro'yxatdan o'chirildi.",
            reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("🔙 A'zolarga qaytish", callback_data="adm:members")]]),
            parse_mode="HTML",
        )
        return

    if d == "mbr:reorder":
        context.user_data["awaiting"] = "member_reorder"
        members = data["members"]
        current = "\n".join(f"{i+1}. {n}" for i, n in enumerate(members))
        await q.edit_message_text(
            f"🔀 <b>Yangi tartibni yozing</b>\n\nHozirgi:\n{current}\n\n"
            f"Ismlarni yangi tartibda yozing, har birini yangi qatorda:\n"
            f"<i>Masalan:\nZizzy\nAzizbek\nShohjahon\n...</i>",
            parse_mode="HTML",
        )
        return

    # ── JARIMALAR ──────────────────────────────
    if d == "adm:fines":
        fines = data.get("fines", {})
        members = data["members"]
        lines = []
        kb = []
        for name in members:
            total = fines.get(name, {}).get("total", 0)
            lines.append(f"👤 <b>{name}</b>: ${total}")
            kb.append([InlineKeyboardButton(f"{name} — ${total}", callback_data=f"fine:user:{name}")])
        kb.append([InlineKeyboardButton("🔙 Orqaga", callback_data="adm:back")])
        await q.edit_message_text(
            "💸 <b>Jarimalar</b>\n\n" + "\n".join(lines) + "\n\nKimni tahrirlash?",
            reply_markup=InlineKeyboardMarkup(kb),
            parse_mode="HTML",
        )
        return

    if d.startswith("fine:user:"):
        name  = d.split("fine:user:")[1]
        total = data.get("fines", {}).get(name, {}).get("total", 0)
        hist  = data.get("fines", {}).get(name, {}).get("history", [])
        hist_txt = "\n".join(f"  • {h['date']}: ${h['amount']}" for h in hist[-5:]) or "  —"
        context.user_data["fine_name"] = name
        kb = [
            [InlineKeyboardButton("➕ Qo'shish",    callback_data=f"fine:add:{name}"),
             InlineKeyboardButton("➖ Kamaytirish", callback_data=f"fine:sub:{name}")],
            [InlineKeyboardButton("✏️ Aniq summa",  callback_data=f"fine:set:{name}")],
            [InlineKeyboardButton("🗑 0 ga tushirish", callback_data=f"fine:clr:{name}")],
            [InlineKeyboardButton("🔙 Orqaga",      callback_data="adm:fines")],
        ]
        await q.edit_message_text(
            f"👤 <b>{name}</b>\n💸 Jarima: <b>${total}</b>\n\nSo'nggi:\n{hist_txt}\n\nNima qilish?",
            reply_markup=InlineKeyboardMarkup(kb),
            parse_mode="HTML",
        )
        return

    if d.startswith("fine:clr:"):
        name = d.split("fine:clr:")[1]
        if name in data["fines"]:
            data["fines"][name]["total"] = 0
            data["fines"][name]["history"].append({
                "date": today_str(), "amount": 0, "reason": "Admin tozaladi"
            })
        save_data(data)
        await q.edit_message_text(
            f"✅ <b>{name}</b> ning jarimasi tozalandi.",
            reply_markup=InlineKeyboardMarkup([[InlineKeyboardButton("🔙 Jarimalar", callback_data="adm:fines")]]),
            parse_mode="HTML",
        )
        return

    if d.startswith("fine:add:") or d.startswith("fine:sub:") or d.startswith("fine:set:"):
        action, name = d.split(":", 1)[0].split("fine:")[1], ":".join(d.split(":")[2:])
        # re-parse properly
        parts = d.split(":")
        action = parts[1]
        name   = ":".join(parts[2:])
        context.user_data["fine_name"]           = name
        context.user_data["fine_action"]         = action
        context.user_data["awaiting_fine_amount"] = True
        prompts = {
            "add": f"➕ <b>{name}</b> ga qancha qo'shish? Summa yozing:",
            "sub": f"➖ <b>{name}</b> dan qancha kamaytirish? Summa yozing:",
            "set": f"✏️ <b>{name}</b> ning jarimasi necha bo'lsin? Yozing:",
        }
        await q.edit_message_text(prompts.get(action, "Summa yozing:"), parse_mode="HTML")
        return


# ──────────────────────────────────────────────
#  Matn handler
# ──────────────────────────────────────────────

async def handle_text(update: Update, context: ContextTypes.DEFAULT_TYPE):
    if not update.message:
        return
    text = (update.message.text or "").strip()
    uid  = update.effective_user.id

    # Admin: jarima summasi
    if is_admin(uid) and context.user_data.get("awaiting_fine_amount"):
        try:
            amount = float(text)
            if amount < 0:
                raise ValueError
        except ValueError:
            await update.message.reply_text("❌ Musbat son yozing (masalan: 10)")
            return
        context.user_data["awaiting_fine_amount"] = False
        name   = context.user_data.get("fine_name")
        action = context.user_data.get("fine_action")
        data   = load_data()
        if name not in data["fines"]:
            data["fines"][name] = {"total": 0, "history": []}
        old = data["fines"][name]["total"]
        reasons = {
            "add": f"Admin qo'shdi (+${amount})",
            "sub": f"Admin kamaydi (-${amount})",
            "set": f"Admin o'rnatdi (=${amount})",
        }
        if action == "add":
            data["fines"][name]["total"] = old + amount
        elif action == "sub":
            data["fines"][name]["total"] = max(0, old - amount)
        elif action == "set":
            data["fines"][name]["total"] = amount
        data["fines"][name]["history"].append({
            "date": today_str(), "amount": amount, "reason": reasons.get(action, "")
        })
        new = data["fines"][name]["total"]
        save_data(data)
        await update.message.reply_text(
            f"✅ <b>{name}</b>: ${old} → <b>${new}</b>",
            parse_mode="HTML",
        )
        return

    # Admin: yangi a'zo ismi
    if is_admin(uid) and context.user_data.get("awaiting") == "member_add":
        name = text.strip()
        if not name:
            await update.message.reply_text("❌ Ism bo'sh bo'lmasin.")
            return
        context.user_data.pop("awaiting")
        data = load_data()
        if name not in data["members"]:
            data["members"].append(name)
            save_data(data)
            await update.message.reply_text(
                f"✅ <b>{name}</b> a'zolarga qo'shildi!\n/admin — panelga qaytish",
                parse_mode="HTML",
            )
        else:
            await update.message.reply_text(f"⚠️ <b>{name}</b> allaqachon ro'yxatda!", parse_mode="HTML")
        return

    # Admin: tartibni o'zgartirish
    if is_admin(uid) and context.user_data.get("awaiting") == "member_reorder":
        names = [n.strip() for n in text.strip().splitlines() if n.strip()]
        data  = load_data()
        # Tekshirish
        current_set = set(data["members"])
        new_set     = set(names)
        if new_set != current_set:
            missing = current_set - new_set
            extra   = new_set - current_set
            msg = "❌ Ro'yxat to'g'ri emas!\n"
            if missing:
                msg += f"Yetishmayapti: {', '.join(missing)}\n"
            if extra:
                msg += f"Ortiqcha: {', '.join(extra)}"
            await update.message.reply_text(msg)
            return
        context.user_data.pop("awaiting")
        data["members"] = names
        save_data(data)
        new_list = "\n".join(f"{i+1}. {n}" for i, n in enumerate(names))
        await update.message.reply_text(
            f"✅ Yangi tartib saqlandi!\n\n{new_list}\n\n/admin — panelga qaytish",
        )
        return

    # DONE tekshiruvi — istalgan kishi
    await handle_done(update, context)


# ──────────────────────────────────────────────
#  main()
# ──────────────────────────────────────────────

def main():
    app = Application.builder().token(BOT_TOKEN).build()

    app.add_handler(CommandHandler("start",    cmd_start))
    app.add_handler(CommandHandler("today",    cmd_today))
    app.add_handler(CommandHandler("schedule", cmd_schedule))
    app.add_handler(CommandHandler("fines",    cmd_fines))
    app.add_handler(CommandHandler("myfines",  cmd_myfines))
    app.add_handler(CommandHandler("done",     cmd_done_cmd))
    app.add_handler(CommandHandler("remind",   cmd_remind))
    app.add_handler(CommandHandler("admin",    cmd_admin))

    app.add_handler(CallbackQueryHandler(on_callback))
    app.add_handler(MessageHandler(filters.TEXT & ~filters.COMMAND, handle_text))

    jq = app.job_queue
    jq.run_daily(send_daily_reminder, time=REMINDER_TIME, name="reminder")
    jq.run_daily(check_and_fine,      time=DEADLINE_TIME, name="fine_check")

    logger.info("✅ Bot ishga tushdi! (v3)")
    app.run_polling(allowed_updates=Update.ALL_TYPES)


if __name__ == "__main__":
    main()
