"""What the server says to people, in Amharic (PRD 16).

Each key is a sentence exactly as the code writes it in English, with every
``{hole}`` named; the Amharic fills the same holes.  ``app.core.language``
finds the sentence a message was made from and says it in Amharic, so the
code that raises an error or writes a notification stays in plain English.

Written to be read by somebody who left school after grade 10: short
sentences, everyday words, and what to do next rather than why.

``tests/test_server_amharic.py`` fails when a sentence the phone app can meet
has no Amharic here, or when the two sides disagree about their holes.
"""

from __future__ import annotations

MESSAGES: dict[str, str] = {
    # ------------------------------------------------------------------ #
    # Signing in, signing up, joining
    # ------------------------------------------------------------------ #
    "Email or password is incorrect": "ኢሜይሉ ወይም የይለፍ ቃሉ ትክክል አይደለም።",
    "Phone number or password is incorrect": "ስልክ ቁጥሩ ወይም የይለፍ ቃሉ ትክክል አይደለም።",
    "This account has been disabled": "ይህ መለያ ተዘግቷል። የሱቁን ባለቤት ያነጋግሩ።",
    "This account is no longer active": "ይህ መለያ ከአሁን በኋላ አይሰራም።",
    "Session expired, please sign in again": "የመግቢያ ጊዜዎ አልቋል፤ እባክዎ እንደገና ይግቡ።",
    "Sign in again with the code from your authenticator app": (
        "በአረጋጋጭ መተግበሪያዎ ኮድ እንደገና ይግቡ።"
    ),
    # Confirming a phone number by SMS at sign-up.
    "Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44": (
        "የኢትዮ ቴሌኮም (09…) ወይም የሳፋሪኮም (07…) ሞባይል ቁጥር ያስገቡ። ለምሳሌ 0911 22 33 44"
    ),
    "Wait a minute before asking for another code": "ሌላ ኮድ ከመጠየቅዎ በፊት አንድ ደቂቃ ይጠብቁ።",
    "A Telegram username is 5 to 32 letters, numbers or _, and starts with a letter": (
        "የቴሌግራም ስም ከ5 እስከ 32 ፊደል፣ ቁጥር ወይም _ ነው። በፊደል ይጀምራል።"
    ),
    "Too many codes for this number today. Try again tomorrow.": (
        "ዛሬ ለዚህ ቁጥር ብዙ ኮድ ተልኳል። ነገ እንደገና ይሞክሩ።"
    ),
    "The code could not be sent. Try again in a few minutes.": (
        "ኮዱ አልተላከም። ከጥቂት ደቂቃዎች በኋላ እንደገና ይሞክሩ።"
    ),
    "That code is not right. Check the SMS and try again.": (
        "ኮዱ ትክክል አይደለም። መልዕክቱን አይተው እንደገና ይሞክሩ።"
    ),
    "That code has expired. Ask for a new one.": "ኮዱ ጊዜው አልፏል። አዲስ ኮድ ይጠይቁ።",
    "Too many wrong tries. Ask for a new code.": "ብዙ ጊዜ ተሳስተዋል። አዲስ ኮድ ይጠይቁ።",
    "Ask for a code first": "መጀመሪያ ኮድ ይጠይቁ።",
    "A mobile number is needed to open a shop": "ሱቅ ለመክፈት የሞባይል ቁጥር ያስፈልጋል።",
    "Confirm your phone number with the code sent by SMS": (
        "በኤስኤምኤስ በተላከው ኮድ ስልክ ቁጥርዎን ያረጋግጡ።"
    ),
    "Suqe: your code is {code}. It works for 10 minutes. Do not share it with anyone.": (
        "ሱቄ፦ ኮድዎ {code} ነው። ለ10 ደቂቃ ይሰራል። ለማንም አያጋሩ።"
    ),
    "This version of Suqe can no longer be used. Update it from {download_url}": (
        "ይህ የሱቄ መተግበሪያ ያረጀ ነው። አዲሱን ከ{download_url} ያውርዱ።"
    ),
    "This version of Suqe can no longer be used. Ask Suqe support for the new one": (
        "ይህ የሱቄ መተግበሪያ ያረጀ ነው። አዲሱን ከሱቄ ድጋፍ ይጠይቁ።"
    ),
    "Sign in to continue": "ለመቀጠል ይግቡ።",
    "Invalid authentication token": "መግቢያዎ አይሰራም፤ እባክዎ እንደገና ይግቡ።",
    "No business selected": "ሱቅ አልተመረጠም።",
    "You do not have access to this business": "ይህን ሱቅ ማግኘት አልተፈቀደልዎትም።",
    "You do not have access to this branch": "ይህን ቅርንጫፍ ማግኘት አልተፈቀደልዎትም።",
    "You do not have access to any branch": "ምንም ቅርንጫፍ ማግኘት አልተፈቀደልዎትም።",
    "You do not have access to this transfer": "ይህን ዝውውር ማየት አልተፈቀደልዎትም።",
    "You do not have permission to perform this action": "ይህን ማድረግ አልተፈቀደልዎትም።",
    "Support access is read-only": "የድጋፍ መግቢያ ለማየት ብቻ ነው።",
    "Platform administrator access is required": "ይህ ለሱቄ አስተዳዳሪ ብቻ ነው።",
    "Use the platform admin API with this token": "ይህ መግቢያ ለሱቄ አስተዳዳሪ ነው።",
    "This administrator account is no longer active": "ይህ የአስተዳዳሪ መለያ ከአሁን በኋላ አይሰራም።",
    "Password must be at most 72 bytes": "የይለፍ ቃሉ በጣም ረጅም ነው።",
    "Business name is required": "የሱቁ ስም ያስፈልጋል።",
    "An account with this email already exists": "በዚህ ኢሜይል የተከፈተ መለያ አለ። ይግቡ፣ ወይም ሌላ ኢሜይል ይጠቀሙ።",
    "An account with this phone number already exists": (
        "በዚህ ስልክ ቁጥር የተከፈተ መለያ አለ። ይግቡ፣ ወይም ሌላ ቁጥር ይጠቀሙ።"
    ),
    "Give a phone number or an email to sign in with": "ለመግባት ስልክ ቁጥር ወይም ኢሜይል ይስጡ።",
    "Give the phone number or email you signed up with": "የተመዘገቡበትን ስልክ ቁጥር ወይም ኢሜይል ይጻፉ።",
    "Give their phone number or email": "ስልክ ቁጥራቸውን ወይም ኢሜይላቸውን ይጻፉ።",
    "Type the whole phone number, like 0911 22 33 44": "ሙሉውን ስልክ ቁጥር ይጻፉ፤ ለምሳሌ 0911 22 33 44",
    "This platform is not accepting new businesses at the moment. Contact the operator to be set up.": (
        "አሁን አዲስ ሱቅ መመዝገብ አይቻልም። ለመመዝገብ ሱቄን ያነጋግሩ።"
    ),
    "This invitation is no longer valid": "ይህ ግብዣ ከአሁን በኋላ አይሰራም።",
    "Choose a password to finish setting up your account": "መለያዎን ለመጨረስ የይለፍ ቃል ይምረጡ።",
    "This reset link is no longer valid. Request a new one.": "ይህ ሊንክ ከአሁን በኋላ አይሰራም። አዲስ ይጠይቁ።",
    "If that address has an account, a reset link is on its way.": (
        "ያ ኢሜይል መለያ ካለው የይለፍ ቃል መቀየሪያ ሊንክ ይላካል።"
    ),
    "Your password has been changed. Sign in with the new one.": "የይለፍ ቃልዎ ተቀይሯል። በአዲሱ ይግቡ።",
    "Codes cannot be sent by SMS yet. Call support to reset your password.": (
        "ኮድ በኤስኤምኤስ መላክ ገና አይቻልም። የይለፍ ቃልዎን ለመቀየር ለድጋፍ ይደውሉ።"
    ),
    "Reset links cannot be sent by email yet. Use your phone number, or call support.": (
        "በኢሜይል ሊንክ መላክ ገና አይቻልም። በስልክ ቁጥርዎ ይቀይሩ፣ ወይም ለድጋፍ ይደውሉ።"
    ),
    "This phone number has no account to reset": "በዚህ ስልክ ቁጥር የተከፈተ መለያ የለም።",
    # Deleting an account.
    "That password is not right": "የይለፍ ቃሉ ትክክል አይደለም።",
    "Only the owner can keep the shop": "ሱቁን ማስቀረት የሚችለው ባለቤቱ ብቻ ነው።",
    "You have not finished joining yet. Use the code your shop owner gave you.": (
        "ገና መቀላቀልዎን አልጨረሱም። የሱቁ ባለቤት የሰጠዎትን ኮድ ይጠቀሙ።"
    ),
    "That code is not right, or it has run out. Ask the shop owner for a new one.": (
        "ኮዱ ትክክል አይደለም፣ ወይም ጊዜው አልፏል። ከሱቁ ባለቤት አዲስ ኮድ ይጠይቁ።"
    ),
    "This phone number already has a password. Type that password to join.": (
        "ይህ ስልክ ቁጥር የይለፍ ቃል አለው። ለመቀላቀል ያንን የይለፍ ቃል ይጻፉ።"
    ),
    "This account already has a password. Type that password to join.": (
        "ይህ መለያ የይለፍ ቃል አለው። ለመቀላቀል ያንን የይለፍ ቃል ይጻፉ።"
    ),
    "Too many attempts. Please wait {minute} and try again.": "ብዙ ጊዜ ተሞክሯል። {minute} ቆይተው እንደገና ይሞክሩ።",
    # ------------------------------------------------------------------ #
    # The team
    # ------------------------------------------------------------------ #
    "This person is already part of the business": "ይህ ሰው ቀድሞውኑ በሱቁ ውስጥ አለ።",
    "That phone number and that email belong to two different people": (
        "ያ ስልክ ቁጥርና ያ ኢሜይል የሁለት የተለያዩ ሰዎች ናቸው።"
    ),
    "Unknown role '{role_name}'": "'{role_name}' የሚባል ሚና የለም።",
    "You cannot disable your own access": "የራስዎን መግቢያ መዝጋት አይችሉም።",
    "This is the only owner. Make someone else an owner first.": (
        "ይህ ብቸኛው ባለቤት ነው። መጀመሪያ ሌላ ሰው ባለቤት ያድርጉ።"
    ),
    "Turn this person's access back on first": "መጀመሪያ የዚህን ሰው መግቢያ መልሰው ይክፈቱ።",
    "You cannot give yourself a code": "ለራስዎ ኮድ መስጠት አይችሉም።",
    "An owner's password cannot be reset with a code": "የባለቤት የይለፍ ቃል በኮድ ሊቀየር አይችልም።",
    "No owner of this business signs in with that phone number": (
        "በዚህ ስልክ ቁጥር የሚገባ የዚህ ንግድ ባለቤት የለም።"
    ),
    "This person also works in another business, so only they can change their password": (
        "ይህ ሰው በሌላ ሱቅም ይሰራል። የይለፍ ቃሉን መቀየር የሚችሉት ራሳቸው ናቸው።"
    ),
    "Add their phone number first: the code works with it": (
        "መጀመሪያ ስልክ ቁጥራቸውን ይጨምሩ፤ ኮዱ የሚሰራው ከስልክ ቁጥሩ ጋር ነው።"
    ),
    "Your plan allows {allowed} {allowed2} and {used} {are} in use, so {adding} more {adding2} would not fit. Upgrade the plan, or deactivate {some} you no longer need.": (
        "ጥቅልዎ {allowed} {allowed2} ይፈቅዳል፤ {used} በስራ ላይ ናቸው። {adding} ተጨማሪ አይበቃም። "
        "ጥቅሉን ያሳድጉ፣ ወይም የማያስፈልጉትን ይዝጉ።"
    ),
    "The main branch cannot be deactivated": "ዋናው ቅርንጫፍ ሊዘጋ አይችልም።",
    "Branch not found": "ቅርንጫፉ አልተገኘም።",
    "Business not found": "ሱቁ አልተገኘም።",
    "Select a branch for this operation": "ለዚህ ቅርንጫፍ ይምረጡ።",
    "This branch has no stock location": "ይህ ቅርንጫፍ የዕቃ ማስቀመጫ የለውም።",
    "{branch_name} has no stock location to record against": "{branch_name} የዕቃ ማስቀመጫ የለውም።",
    "Stock location does not belong to this branch": "ይህ ማስቀመጫ የዚህ ቅርንጫፍ አይደለም።",
    "Unknown timezone '{timezone}'": "'{timezone}' የሚባል የሰዓት ክልል የለም።",
    "'{key}' cannot be changed here": "'{key}' እዚህ ሊቀየር አይችልም።",
    # ------------------------------------------------------------------ #
    # Products and prices
    # ------------------------------------------------------------------ #
    "Product name is required": "የዕቃው ስም ያስፈልጋል።",
    "Product not found": "ዕቃው አልተገኘም።",
    "This product is not available": "ይህ ዕቃ አይገኝም።",
    "This product is not available at the moment": "ይህ ዕቃ አሁን አይገኝም።",
    "{display_name} is no longer available": "{display_name} ከአሁን በኋላ አይገኝም።",
    # What an owner chooses to show with a product.
    "A product cannot be shown with itself.": "አንድ ዕቃ ከራሱ ጋር ሊታይ አይችልም።",
    "Choose at most {max_picks} products to show with it.": "ቢበዛ {max_picks} ዕቃዎችን ይምረጡ።",
    "One of those products is not in this shop's catalogue.": (
        "ከተመረጡት አንዱ በዚህ ሱቅ ዝርዝር ውስጥ የለም።"
    ),
    # Counting the drawer at the end of a day.
    "A day that has not come yet cannot be counted.": "ገና ያልደረሰ ቀን መቁጠር አይቻልም።",
    "Money in a drawer cannot be less than nothing.": "በመሳቢያ ያለ ገንዘብ ከዜሮ ማነስ አይችልም።",
    # Five goods a day that the app picks, counted against the books.
    "No stock is written down here yet. Count your stock first.": (
        "እዚህ ገና ክምችት አልተመዘገበም። መጀመሪያ ክምችት ይቁጠሩ።"
    ),
    "There is nothing here to count quickly. "
    "Goods sold by weight, or more than 100 of one, are left out.": (
        "እዚህ ቶሎ የሚቆጠር ዕቃ የለም። በሚዛን የሚሸጥ ወይም ከ100 በላይ ያለው አይመረጥም።"
    ),
    "This branch is closed.": "ይህ ቅርንጫፍ ተዘግቷል።",
    "That day is over. Count today's items.": "ያ ቀን አልፏል። የዛሬዎቹን ዕቃዎች ይቁጠሩ።",
    "Somebody else has just counted this. Look at it again.": (
        "ይህን ሌላ ሰው አሁን ቆጥሮታል። እንደገና ይመልከቱ።"
    ),
    "The stock was put right already. It is counted for today.": (
        "ክምችቱ አስቀድሞ ተስተካክሏል። የዛሬው ቆጠራ አልቋል።"
    ),
    "That is too long. Say it in a few words.": "በጣም ረጅም ነው። በአጭሩ ይጻፉ።",
    "The count fits the books. There is nothing to put right.": (
        "ቆጠራው ልክ ነው። የሚስተካከል ነገር የለም።"
    ),
    "Count it once more first.": "መጀመሪያ አንድ ጊዜ እንደገና ይቁጠሩ።",
    "This stock was changed after the count. Count these goods again.": (
        "ከቆጠራው በኋላ ክምችቱ ተቀይሯል። ዕቃውን እንደገና ይቁጠሩ።"
    ),
    # A shared phone sending a colleague's sale, made with no connection.
    "The person who made this sale is not on this shop's staff.": (
        "ይህን ሽያጭ የሰራው ሰው የዚህ ሱቅ ሰራተኛ አይደለም።"
    ),
    "{name} may not sell in this shop.": "{name} በዚህ ሱቅ መሸጥ አይችሉም።",
    "{name} may not sell from {branch_name}.": "{name} ከ{branch_name} መሸጥ አይችሉም።",
    "Barcode '{barcode}' is already used by another product": "ባርኮድ '{barcode}' ለሌላ ዕቃ ተሰጥቷል።",
    "SKU '{sku}' is already used by another product": "የዕቃ ኮድ '{sku}' ለሌላ ዕቃ ተሰጥቷል።",
    # Packs: a carton of 24, a sack of 50 kg.
    "Barcode '{barcode}' is already on a pack of {display_name}": (
        "{display_name}፦ ባርኮድ '{barcode}' ጥቅሉ ላይ አለ።"
    ),
    "Give each pack a name, like Carton or Sack": "ለእያንዳንዱ ጥቅል ስም ይስጡ፤ ለምሳሌ ካርቶን ወይም ጆንያ።",
    "Say how many are in one {name}": "በአንድ {name} ውስጥ ስንት እንዳለ ይጻፉ።",
    "{display_name} has two packs called {name}": "{display_name} {name} የሚባሉ ሁለት ጥቅሎች አሉት።",
    "That pack is not one of this product's": "ይህ ጥቅል የዚህ ዕቃ አይደለም።",
    "That pack is not one of {display_name}'s. Choose the product again.": (
        "{display_name}፦ ይህ ጥቅል የእሱ አይደለም። ዕቃውን እንደገና ይምረጡ።"
    ),
    "{name} comes in more than one kind. Set the packs of each kind.": (
        "{name} ከአንድ በላይ ዓይነት አለው። የእያንዳንዱን ዓይነት ጥቅል ያስገቡ።"
    ),
    "No product found for barcode {barcode}": "ባርኮድ {barcode} ያለው ዕቃ አልተገኘም።",
    "Prices cannot be negative": "ዋጋ ከዜሮ በታች ሊሆን አይችልም።",
    "Unit price cannot be negative": "የአንዱ ዋጋ ከዜሮ በታች ሊሆን አይችልም።",
    "Unit cost cannot be negative": "የአንዱ ወጪ ከዜሮ በታች ሊሆን አይችልም።",
    "Tax rate cannot be negative": "የታክስ መጠን ከዜሮ በታች ሊሆን አይችልም።",
    "Give a category id or a category name, not both": "የምድቡን ስም ወይም መለያ ብቻ ይስጡ፣ ሁለቱንም አይደለም።",
    "No pricing rule is set yet. Add a default rule in settings first.": (
        "ገና የዋጋ ደንብ አልተቀመጠም። መጀመሪያ በቅንብሮች ውስጥ ይጨምሩ።"
    ),
    "A category rule needs a category": "የዓይነት ደንብ ዓይነት ያስፈልገዋል።",
    "A product group needs a name": "የዕቃ ዓይነቱ ስም ያስፈልገዋል።",
    "There is already a product group with that name": "በዚህ ስም ሌላ የዕቃ ዓይነት አለ።",
    "This product group has its own price rule. Remove the rule first.": (
        "ይህ የዕቃ ዓይነት የራሱ የዋጋ ደንብ አለው። መጀመሪያ ደንቡን ያጥፉ።"
    ),
    "A product rule needs a product": "የዕቃ ደንብ ዕቃ ያስፈልገዋል።",
    "Margin cannot be negative": "ትርፍ ከዜሮ በታች ሊሆን አይችልም።",
    "Markup cannot be negative": "ጭማሪ ከዜሮ በታች ሊሆን አይችልም።",
    "Gross margin must be below 100%": "ትርፉ ከ100% በታች መሆን አለበት።",
    "'{value}' is not a number": "'{value}' ቁጥር አይደለም።",
    # ------------------------------------------------------------------ #
    # Selling
    # ------------------------------------------------------------------ #
    "A sale needs at least one product": "ሽያጩ ቢያንስ አንድ ዕቃ ያስፈልገዋል።",
    "Sale quantities must be positive": "የሚሸጠው ብዛት ከዜሮ በላይ መሆን አለበት።",
    "Quantities must be positive": "ብዛቱ ከዜሮ በላይ መሆን አለበት።",
    "Quantity cannot be zero": "ብዛቱ ዜሮ ሊሆን አይችልም።",
    "Not enough stock for {display_name}: {current} available, {quantity} required": (
        "{display_name} በቂ የለም፤ ያለው {current} ብቻ ነው፣ የተጠየቀው {quantity} ነው።"
    ),
    "The logo must be smaller than 2MB. Use a smaller picture.": (
        "ሎጎው ከ2MB ያነሰ መሆን አለበት። ትንሽ ስዕል ይጠቀሙ።"
    ),
    "That file is not a picture. Use a PNG, JPEG or WebP picture.": (
        "ይህ ፋይል ስዕል አይደለም። PNG፣ JPEG ወይም WebP ስዕል ይጠቀሙ።"
    ),
    "That file is not a picture or a PDF. Send a photo of the slip, or a PDF.": (
        "ይህ ፋይል ስዕል ወይም PDF አይደለም። የደረሰኙን ፎቶ ወይም PDF ይላኩ።"
    ),
    "Discount cannot be negative": "ቅናሽ ከዜሮ በታች ሊሆን አይችልም።",
    "Discounts cannot be negative": "ቅናሽ ከዜሮ በታች ሊሆን አይችልም።",
    "Discount cannot exceed the line total": "ቅናሹ ከዕቃው ዋጋ መብለጥ አይችልም።",
    "Discount percentage must be between 0 and 100%": "የቅናሽ መቶኛ ከ0 እስከ 100% መሆን አለበት።",
    "Give a discount amount or a percentage, not both": "የቅናሽ መጠን ወይም መቶኛ ብቻ ይስጡ፣ ሁለቱንም አይደለም።",
    "Discount of {applied} exceeds the {cap} limit for {display_name}; ask a manager to approve it": (
        "{display_name}፦ የ{applied} ቅናሽ ከተፈቀደው {cap} ይበልጣል፤ ሥራ አስኪያጁ እንዲፈቅድ ይጠይቁ።"
    ),
    "The price of {display_name} is {applied} below the shop's price, more than the {cap} limit; ask a manager to approve it": (
        "{display_name}፦ ዋጋው ከሱቁ ዋጋ በ{applied} ቀንሷል፤ ከተፈቀደው {cap} ይበልጣል። ሥራ አስኪያጁ እንዲፈቅድ ይጠይቁ።"
    ),
    "Only a manager can lower the tax on {display_name}": (
        "{display_name}፦ ግብሩን መቀነስ የሚችለው ሥራ አስኪያጅ ብቻ ነው።"
    ),
    "Payment amount must be positive": "የክፍያው መጠን ከዜሮ በላይ መሆን አለበት።",
    "Payment amounts must be positive": "የክፍያው መጠን ከዜሮ በላይ መሆን አለበት።",
    "Payments of {paid} exceed the sale total of {total_amount}": (
        "የተከፈለው {paid} ከሽያጩ ጠቅላላ ዋጋ {total_amount} ይበልጣል።"
    ),
    "Select a customer before recording a credit sale": "በዱቤ ከመሸጥዎ በፊት ደንበኛ ይምረጡ።",
    "A walk-in customer cannot buy on credit. Add the buyer with their name and phone first.": (
        "አላፊ ደንበኛ በዱቤ መግዛት አይችልም። መጀመሪያ የገዢውን ስምና ስልክ ያስገቡ።"
    ),
    "{name} would owe {projected}, above the credit limit of {limit}": (
        "{name} {projected} ዕዳ ይኖርባቸዋል፤ ይህ ከዕዳ ገደባቸው {limit} ይበልጣል።"
    ),
    "This account is read-only. Renew the subscription to record new sales.": (
        "ለማየት ብቻ ይቻላል። ለመሸጥ ክፍያዎን ያድሱ።"
    ),
    "This account is read-only. Renew the subscription to record returns.": (
        "ለማየት ብቻ ይቻላል። ተመላሽ ለመመዝገብ ክፍያዎን ያድሱ።"
    ),
    "This account is read-only. Your data is safe — subscribe to continue recording new transactions.": (
        "ለማየት ብቻ ይቻላል። መረጃዎ ደህና ነው። ለመቀጠል ይክፈሉ።"
    ),
    # Voids and returns
    "A reason is required to void a sale": "ሽያጭን ለመሰረዝ ምክንያት ያስፈልጋል።",
    "This sale is already voided": "ይህ ሽያጭ ቀድሞ ተሰርዟል።",
    "Sale {number} has {return} against it. Voiding it now would reverse the returned goods a second time.": (
        "ሽያጭ {number} ላይ {return} አለ። አሁን መሰረዝ የተመለሱትን ዕቃዎች ሁለተኛ ጊዜ ይመልሳል።"
    ),
    "A reason is required to take goods back": "ዕቃ መልሶ ለመቀበል ምክንያት ያስፈልጋል።",
    "A return needs at least one line": "ቢያንስ አንድ የሚመለስ ዕቃ ያስፈልጋል።",
    "Return quantities must be positive": "የሚመለሰው ብዛት ከዜሮ በላይ መሆን አለበት።",
    "That line is not part of this sale": "ያ ዕቃ የዚህ ሽያጭ አካል አይደለም።",
    "Only {remaining} of {description} can still be returned; {quantity} was asked for.": (
        "{description}፦ መመለስ የሚቻለው {remaining} ብቻ ነው፤ የተጠየቀው {quantity} ነው።"
    ),
    "This sale was voided, so there is nothing to return against. A void already reversed its stock and its money.": (
        "ይህ ሽያጭ ተሰርዟል፤ የሚመለስ ነገር የለም። ዕቃውና ገንዘቡ ቀድሞ ተመልሰዋል።"
    ),
    "'{refund_method}' is not a payment method": "'{refund_method}' የክፍያ መንገድ አይደለም።",
    "'credit_note' is not a way to hand money back. Value owed against an outstanding balance is credited automatically.": (
        "ይህ ገንዘብ መመለሻ መንገድ አይደለም። ካልተከፈለ ዕዳ የሚቀነሰው በራሱ ይቀነሳል።"
    ),
    "The delivery charge of {charge} is not part of the sale. Collect it separately.": (
        "የማድረሻ ክፍያው {charge} የሽያጩ አካል አይደለም። ለብቻው ይቀበሉት።"
    ),
    "The delivery charge of {delivery_charge} {currency} is not part of the sale. Collect it separately.": (
        "የማድረሻ ክፍያው {delivery_charge} {currency} የሽያጩ አካል አይደለም። ለብቻው ይቀበሉት።"
    ),
    # ------------------------------------------------------------------ #
    # Customers, suppliers and credit
    # ------------------------------------------------------------------ #
    "A customer needs a name": "ደንበኛው ስም ያስፈልገዋል።",
    "A supplier needs a name": "አቅራቢው ስም ያስፈልገዋል።",
    "{model_name} is required": "{model_name} ያስፈልጋል።",
    "{model_name} not found": "{model_name} አልተገኘም።",
    "A credit transaction needs a positive amount": "የዱቤ ሂሳብ ከዜሮ በላይ መጠን ያስፈልገዋል።",
    "Payment of {amount} exceeds the outstanding balance of {balance}": (
        "የ{amount} ክፍያ ካልተከፈለው {balance} ይበልጣል።"
    ),
    "A payment must be for more than nothing": "ክፍያው ከዜሮ በላይ መሆን አለበት።",
    "A payment cannot be dated in the future": "ክፍያ ወደፊት ባለ ቀን ሊመዘገብ አይችልም።",
    "A reason is required to reverse a payment": "ክፍያን ለመቀልበስ ምክንያት ያስፈልጋል።",
    "This payment has already been reversed": "ይህ ክፍያ ቀድሞ ተቀልብሷል።",
    "This was recorded by a return of goods. It cannot be undone.": (
        "ይህ የተመዘገበው ዕቃ ሲመለስ ነው። መቀልበስ አይቻልም።"
    ),
    "Only a payment on a debt can be undone here.": "እዚህ መቀልበስ የሚቻለው የዱቤ ክፍያ ብቻ ነው።",
    "Payment not found": "ክፍያው አልተገኘም።",
    "Credit transaction not found": "ዱቤው አልተገኘም።",
    # Old debts from the paper notebook, and money that pays by itself.
    "A debt cannot be dated after today": "የዱቤው ቀን ከዛሬ በኋላ መሆን አይችልም።",
    "That day is too long ago": "ቀኑ በጣም የቆየ ነው።",
    "{amount} birr from this customer already came in, and was taken off what they owe. Is this another payment?": (
        "ከዚህ ደንበኛ {amount} ብር ገብቶ ከዱቤው ተቀንሷል። ይህ ሌላ ክፍያ ነው?"
    ),
    "Nothing is left to pay.": "የቀረ ዱቤ የለም።",
    "Somebody has already answered this.": "ለዚህ ሌላ ሰው ቀድሞ መልስ ሰጥቷል።",
    # The customer's own page (services/debt_page).
    "This page is closed. Ask the shop to send you a new link.": (
        "ይህ ገጽ ተዘግቷል። ሱቁ አዲስ ሊንክ እንዲልክልዎ ይጠይቁ።"
    ),
    "This shop's pages are closed for now.": "የዚህ ሱቅ ገጾች ለጊዜው ተዘግተዋል።",
    "This customer has no page. Add the buyer with their name and phone first.": (
        "ለዚህ ደንበኛ ገጽ የለም። መጀመሪያ የገዢውን ስምና ስልክ ያስገቡ።"
    ),
    "This payment is already here. It was taken off what you owe.": (
        "ይህ ክፍያ ደርሷል። ከዱቤዎ ተቀንሷል።"
    ),
    "The shop is still looking at what you sent before. Call them if it is urgent.": (
        "ሱቁ በፊት የላኩትን ገና እያየ ነው። የሚያስቸኩል ከሆነ ይደውሉላቸው።"
    ),
    "Choose the bank, or telebirr.": "ባንኩን ወይም ቴሌብርን ይምረጡ።",
    "Write the account number, or the phone number for telebirr.": (
        "የሂሳብ ቁጥሩን ይጻፉ። ለቴሌብር የስልክ ቁጥሩን ይጻፉ።"
    ),
    "At most {most} accounts can be listed.": "ቢበዛ {most} ሂሳብ መጻፍ ይቻላል።",
    # Whether the money came in (services/payment_check).
    "This payment was already used for sale {number}.": (
        "ይህ ክፍያ ቀድሞ ለሽያጭ {number} ተመዝግቧል።"
    ),
    "This payment was already used.": "ይህ ክፍያ ቀድሞ ተመዝግቧል።",
    "Only {amount} birr came in, not {asked}.": "የገባው {amount} ብር ብቻ ነው፤ {asked} አይደለም።",
    "That is not a payment number. It has letters and digits, like DAB1C2D3E4.": (
        "ይህ የክፍያ ቁጥር አይደለም። ፊደልና ቁጥር አለው፤ ለምሳሌ DAB1C2D3E4።"
    ),
    "The money for this sale was already seen.": "የዚህ ሽያጭ ገንዘብ መግባቱ ቀድሞ ታይቷል።",
    "Choose at least one bank.": "ቢያንስ አንድ ባንክ ይምረጡ።",
    "This phone has already been turned off.": "ይህ ስልክ የገባ ገንዘብ ማሳወቅ ቀድሞ አቁሟል።",
    "This phone no longer passes on payments. Turn it on again in Suqe.": (
        "ይህ ስልክ የገባ ገንዘብ ማሳወቅ አቁሟል። ሱቄ ውስጥ እንደገና ያስጀምሩት።"
    ),
    "A reason is required to cancel a credit transaction": "የዱቤ ሂሳብ ለመሰረዝ ምክንያት ያስፈልጋል።",
    "This transaction has been cancelled": "ይህ ሂሳብ ተሰርዟል።",
    "This transaction is already cancelled": "ይህ ሂሳብ ቀድሞ ተሰርዟል።",
    "Unknown due-date choice '{preset}'": "'{preset}' የሚባል የመክፈያ ቀን ምርጫ የለም።",
    # ------------------------------------------------------------------ #
    # Expenses: rent, wages, transport — money out that buys no stock
    # ------------------------------------------------------------------ #
    "An expense must be more than zero": "ወጪው ከዜሮ በላይ መሆን አለበት።",
    "An expense is paid in money: cash, bank or mobile money": (
        "ወጪ በገንዘብ ይከፈላል፦ በጥሬ ገንዘብ፣ በባንክ ወይም በሞባይል።"
    ),
    "An expense cannot be dated after today": "የወጪው ቀን ከዛሬ በኋላ መሆን አይችልም።",
    "An expense can be dated at most one year back": "የወጪው ቀን ከአንድ ዓመት በፊት መሆን አይችልም።",
    "Write what this expense was for": "ወጪው ለምን እንደሆነ ይጻፉ።",
    "Expense not found": "ወጪው አልተገኘም።",
    "This expense is already cancelled": "ይህ ወጪ ቀድሞ ተሰርዟል።",
    "Write why this expense is cancelled": "ወጪው ለምን እንደተሰረዘ ይጻፉ።",
    # ------------------------------------------------------------------ #
    # Stock: deliveries, counts, write-offs, transfers
    # ------------------------------------------------------------------ #
    "A purchase needs at least one product": "ገቢው ቢያንስ አንድ ዕቃ ያስፈልገዋል።",
    "Purchase quantities must be positive": "የገባው ብዛት ከዜሮ በላይ መሆን አለበት።",
    "Amount paid cannot be negative": "የተከፈለው ከዜሮ በታች ሊሆን አይችልም።",
    "Amount paid ({amount_paid}) is more than the purchase total ({total_amount})": (
        "የተከፈለው ({amount_paid}) ከገቢው ጠቅላላ ዋጋ ({total_amount}) ይበልጣል።"
    ),
    "Unknown cost allocation method '{cost_allocation_method}'": (
        "'{cost_allocation_method}' የሚባል የወጪ ማከፋፈያ መንገድ የለም።"
    ),
    "A counted quantity cannot be negative": "የተቆጠረው ብዛት ከዜሮ በታች ሊሆን አይችልም።",
    "Enter a quantity for at least one product": "ቢያንስ ለአንድ ዕቃ ብዛት ይጻፉ።",
    "This count has already been posted": "ይህ ቆጠራ ቀድሞ ተመዝግቧል።",
    "This count is no longer open": "ይህ ቆጠራ ከአሁን በኋላ ክፍት አይደለም።",
    "A reason note is required for stock adjustments": "ክምችት ለማስተካከል ምክንያት ይጻፉ።",
    "Unsupported adjustment reason": "ይህ የማስተካከያ ምክንያት አይቻልም።",
    "{reason} must increase stock": "{reason} ክምችትን መጨመር አለበት።",
    "{reason} must reduce stock": "{reason} ክምችትን መቀነስ አለበት።",
    "Stock movement quantity cannot be zero": "የክምችት ለውጡ ዜሮ ሊሆን አይችልም።",
    "Choose two different locations": "ሁለት የተለያዩ ቦታዎችን ይምረጡ።",
    "Add at least one product to the transfer": "ቢያንስ አንድ ዕቃ ወደ ዝውውሩ ይጨምሩ።",
    "Add at least one product to the request": "ቢያንስ አንድ ዕቃ ወደ ጥያቄው ይጨምሩ።",
    "Transfer quantities must be positive": "የሚዘዋወረው ብዛት ከዜሮ በላይ መሆን አለበት።",
    "Requested quantities must be positive": "የተጠየቀው ብዛት ከዜሮ በላይ መሆን አለበት።",
    "Received quantity cannot be negative": "የደረሰው ብዛት ከዜሮ በታች ሊሆን አይችልም።",
    "Received quantity cannot exceed the dispatched quantity; post a separate adjustment instead": (
        "የደረሰው ከተላከው ሊበልጥ አይችልም፤ ልዩነቱን ለብቻው ያስተካክሉ።"
    ),
    "Only a dispatched transfer can be received": "የተላከ ዝውውር ብቻ ነው የሚቀበሉት።",
    "Transfer is already {status}": "ዝውውሩ ቀድሞ {status} ነው።",
    "A {status} transfer cannot be cancelled": "{status} የሆነ ዝውውር ሊሰረዝ አይችልም።",
    "Only a request awaiting a decision can be decided; this one is {status}": (
        "ውሳኔ የሚጠብቅ ጥያቄ ብቻ ነው የሚወሰነው፤ ይህ {status} ነው።"
    ),
    "Only an approved request can be accepted; this one is {status}": (
        "የተፈቀደ ጥያቄ ብቻ ነው የሚቀበሉት፤ ይህ {status} ነው።"
    ),
    "Say why the request is being refused": "ጥያቄው ለምን ውድቅ እንደተደረገ ይጻፉ።",
    "Ask a different branch — stock already in your own branch needs a transfer, not a request": (
        "ይህ ዕቃ በራስዎ ቅርንጫፍ አለ። ሌላ ቅርንጫፍ ይጠይቁ።"
    ),
    "{source_name} has {available} of {display_name} left, and the request is for {quantity_sent}": (
        "{source_name} ላይ {display_name} {available} ብቻ ቀርቷል፤ የተጠየቀው {quantity_sent} ነው።"
    ),
    "Request not found": "ጥያቄው አልተገኘም።",
    # ------------------------------------------------------------------ #
    # The online shop and its orders
    # ------------------------------------------------------------------ #
    "A proforma needs at least one line": "ትዕዛዙ ቢያንስ አንድ ዕቃ ያስፈልገዋል።",
    "Each line needs a product or a description": "እያንዳንዱ መስመር ዕቃ ወይም መግለጫ ያስፈልገዋል።",
    "A proforma that is {status} can no longer be changed": "{status} የሆነ ትዕዛዝ ከአሁን በኋላ ሊቀየር አይችልም።",
    "'{description}' is not linked to a product, so it cannot be sold. Edit the proforma and choose a product for each line.": (
        "'{description}' ከዕቃ ጋር አልተያያዘም፤ ሊሸጥ አይችልም። ትዕዛዙን አስተካክለው ለእያንዳንዱ መስመር ዕቃ ይምረጡ።"
    ),
    "Give every item a price before sending: {items}": "ከመላክዎ በፊት ለእያንዳንዱ ዕቃ ዋጋ ይስጡ፦ {items}",
    "This proforma became a sale; void the sale instead": "ይህ ትዕዛዝ ሽያጭ ሆኗል፤ በምትኩ ሽያጩን ይሰርዙ።",
    "This proforma has already been converted to a sale": "ይህ ትዕዛዝ ቀድሞ ሽያጭ ሆኗል።",
    "This proforma has been cancelled": "ይህ ትዕዛዝ ተሰርዟል።",
    "This proforma is already cancelled": "ይህ ትዕዛዝ ቀድሞ ተሰርዟል።",
    "This proforma has expired. Ask the seller for a new one.": "የዚህ ትዕዛዝ ጊዜ አልፏል። ሻጩን አዲስ ይጠይቁ።",
    "This proforma is already {status}": "ይህ ትዕዛዝ ቀድሞ {status} ነው።",
    "This proforma is {status}": "ይህ ትዕዛዝ {status} ነው።",
    "This proforma link is no longer valid": "ይህ የትዕዛዝ ሊንክ ከአሁን በኋላ አይሰራም።",
    "The seller has not sent this proforma yet": "ሻጩ ገና ይህን ትዕዛዝ አልላኩም።",
    "The seller has not sent a price for this yet, so there is nothing to pay. They will send the proforma first.": (
        "ሻጩ ገና ዋጋ አልላኩም፤ የሚከፈል ነገር የለም። መጀመሪያ ዋጋውን ይልካሉ።"
    ),
    "There are already several slips against this proforma. Contact the seller directly instead.": (
        "በዚህ ትዕዛዝ ላይ ብዙ የክፍያ ማረጋገጫዎች አሉ። ሻጩን በቀጥታ ያነጋግሩ።"
    ),
    "The validity date is in the past": "የሚያበቃበት ቀን ያለፈ ነው።",
    "The delivery charge cannot be negative": "የማድረሻ ክፍያ ከዜሮ በታች ሊሆን አይችልም።",
    "Who is this proforma for?": "ይህ ትዕዛዝ ለማን ነው?",
    "Please give your name": "እባክዎ ስምዎን ይጻፉ።",
    "Please give a phone number we can reach you on": "እባክዎ የምናገኝዎትን ስልክ ቁጥር ይጻፉ።",
    "Please give a phone number the seller can reach you on": "እባክዎ ሻጩ የሚያገኝዎትን ስልክ ቁጥር ይጻፉ።",
    "Please give a phone number the shops can reach you on": "እባክዎ ሱቆቹ የሚያገኙዎትን ስልክ ቁጥር ይጻፉ።",
    "Your basket is empty": "ቅርጫትዎ ባዶ ነው።",
    "Some items in your basket are no longer available. Remove them and try again.": (
        "በቅርጫትዎ ውስጥ ያሉ አንዳንድ ዕቃዎች ከአሁን በኋላ አይገኙም። አውጥተው እንደገና ይሞክሩ።"
    ),
    "A request can hold at most {max_request_lines} different items": (
        "አንድ ጥያቄ ቢበዛ {max_request_lines} የተለያዩ ዕቃዎች ሊይዝ ይችላል።"
    ),
    "A request can hold at most {max_request_total_lines} different items": (
        "አንድ ጥያቄ ቢበዛ {max_request_total_lines} የተለያዩ ዕቃዎች ሊይዝ ይችላል።"
    ),
    "A single request can go to at most {max_request_shops} shops. Split your basket and send them separately.": (
        "አንድ ጥያቄ ቢበዛ ወደ {max_request_shops} ሱቆች ሊላክ ይችላል። ቅርጫቱን ከፍለው ለየብቻ ይላኩ።"
    ),
    "Could not start your request just now. Please try again.": "ጥያቄዎን አሁን መጀመር አልተቻለም። እባክዎ እንደገና ይሞክሩ።",
    "This shop is not on the marketplace. Switch it on first.": "ይህ ሱቅ በገበያ ቦታው ላይ የለም። መጀመሪያ ያብሩት።",
    "Shop not found": "ሱቁ አልተገኘም።",
    "File is larger than the {max_upload_bytes}MB limit": "ፋይሉ ከ{max_upload_bytes}MB ይበልጣል።",
    "File not found": "ፋይሉ አልተገኘም።",
    "'{content_type}' files are not accepted here": "'{content_type}' ፋይሎች እዚህ አይቀበሉም።",
    # ------------------------------------------------------------------ #
    # Lists, reports and the rest
    # ------------------------------------------------------------------ #
    "'{sort}' is not a way to sort these": "በ'{sort}' መደርደር አይቻልም።",
    "Sort must be one of: {sort_orders}": "መደርደሪያው ከነዚህ አንዱ መሆን አለበት፦ {sort_orders}",
    "A custom period can cover at most one year": "የተመረጠው ጊዜ ከአንድ ዓመት መብለጥ አይችልም።",
    "A custom period needs both a start and an end date": "የተመረጠው ጊዜ የመጀመሪያና የመጨረሻ ቀን ያስፈልገዋል።",
    "The end date is before the start date": "የመጨረሻው ቀን ከመጀመሪያው ቀን በፊት ነው።",
    "Invalid storage key": "የፋይሉ መለያ ትክክል አይደለም።",
    # ------------------------------------------------------------------ #
    # What every handler says
    # ------------------------------------------------------------------ #
    "Some of the information provided is not valid": "የተጻፈው መረጃ የተወሰነው ትክክል አይደለም።",
    "That change conflicts with existing data. Refresh and try again.": (
        "ይህ ለውጥ ካለው መረጃ ጋር ይጋጫል። አድሰው እንደገና ይሞክሩ።"
    ),
    "Field required": "ይህ መሞላት አለበት።",
    "Not Found": "አልተገኘም።",
    # ------------------------------------------------------------------ #
    # Notifications: titles, and the pieces of their bodies
    # ------------------------------------------------------------------ #
    "Proforma request {number} from {name}": "ከ{name} አዲስ ትዕዛዝ {number}",
    "Marketplace request {number} from {name}": "ከ{name} የገበያ ቦታ ትዕዛዝ {number}",
    "other shops were asked for the same basket, so price it soon": (
        "ሌሎች ሱቆችም ተጠይቀዋል፤ ስለዚህ ቶሎ ዋጋ ይስጡ"
    ),
    "{name} accepted proforma {number}": "{name} ትዕዛዝ {number}ን ተቀብለዋል",
    "{name} declined proforma {number}": "{name} ትዕዛዝ {number}ን አልተቀበሉም",
    "{amount}. Convert it to a sale when the goods go out.": "{amount}። ዕቃዎቹ ሲወጡ ወደ ሽያጭ ይቀይሩት።",
    "New enquiry from {name}": "ከ{name} አዲስ ጥያቄ",
    "Proof of payment for {number}": "ለ{number} የክፍያ ማረጋገጫ",
    "{sender} says they have paid {amount}. Check your account, then confirm or reject it.": (
        "{sender} {amount} እንደከፈሉ ይናገራሉ። ሂሳብዎን አይተው ያረጋግጡ ወይም ውድቅ ያድርጉ።"
    ),
    "{sender} says they have paid. Check your account, then confirm or reject it.": (
        "{sender} እንደከፈሉ ይናገራሉ። ሂሳብዎን አይተው ያረጋግጡ ወይም ውድቅ ያድርጉ።"
    ),
    "{customer} paid {amount} birr": "{customer} {amount} ብር ከፍለዋል",
    "It came by {way} from {sender}.": "በ{way} ከ{sender} ገብቷል።",
    "It came by {way}.": "በ{way} ገብቷል።",
    "{left} birr is left to pay.": "የቀረው {left} ብር ነው።",
    # The evening message.
    "Choose one of the times in the list.": "ከዝርዝሩ ውስጥ አንድ ሰዓት ይምረጡ።",
    "Choose Amharic or English.": "አማርኛ ወይም እንግሊዝኛ ይምረጡ።",
    "Connect Telegram first.": "መጀመሪያ ቴሌግራም ያገናኙ።",
    "The evening message on Telegram is not ready yet.": "በቴሌግራም የሚመጣው የማታ መልዕክት ገና ዝግጁ አይደለም።",
    "They no longer get the evening message.": "ከእንግዲህ የማታ መልዕክት አይደርሳቸውም።",
    "That day has not come yet.": "ያ ቀን ገና አልመጣም።",
    "Your evening message now comes on Telegram": "የማታ መልዕክትዎ ከአሁን በኋላ በቴሌግራም ይመጣል",
    "It goes to {chat}. If that is not you, disconnect it.": (
        "ወደ {chat} ይሄዳል። እርስዎ ካልሆኑ ግንኙነቱን ያቋርጡ።"
    ),
    "{name} now gets the evening message on Telegram": "{name} የማታ መልዕክት በቴሌግራም ይደርሳቸዋል",
    "{customer} says they paid {amount} birr": "{customer} {amount} ብር እንደከፈሉ ነግረዋል",
    "Look in your account, then say if it came.": "ሂሳብዎን አይተው ገብቶ እንደሆነ ይንገሩ።",
    "{destination_name} is asking {source_name} for stock": "{destination_name} ከ{source_name} ክምችት እየጠየቀ ነው",
    "Request {reference}": "ጥያቄ {reference}",
    "Stock request {reference} was approved": "የክምችት ጥያቄ {reference} ተፈቅዷል",
    "Accept it to bring the stock across.": "ክምችቱን ለማምጣት ይቀበሉት።",
    "Stock request {reference} was turned down": "የክምችት ጥያቄ {reference} ውድቅ ተደርጓል",
    "{reference} is due today": "{reference} ዛሬ መከፈል አለበት",
    "{reference} is overdue": "{reference} የመክፈያ ጊዜው አልፏል",
    "{reference} is due on {date}": "{reference} በ{date} መከፈል አለበት",
    "{amount} owes you on this customer balance. This is an internal note — no message has been sent to them.": (
        "በዚህ የደንበኛ ሂሳብ {amount} ይፈለጋል። ይህ የውስጥ ማስታወሻ ነው — ለደንበኛው ምንም መልዕክት አልተላከም።"
    ),
    "{amount} you owe on this supplier balance. This is an internal note — no message has been sent to them.": (
        "በዚህ የአቅራቢ ሂሳብ {amount} አለብዎት። ይህ የውስጥ ማስታወሻ ነው — ለአቅራቢው ምንም መልዕክት አልተላከም።"
    ),
    "{products} needs restocking": "{products} መሞላት አለበት",
    "{products} need restocking": "{products} መሞላት አለባቸው",
    "{names} and {more} more": "{names} እና ሌሎች {more}",
    "{requests} waiting for your price": "{requests} ዋጋዎን እየጠበቁ ነው",
    "{waiting}. {racing} came through the marketplace, where other shops were asked for the same basket.": (
        "{waiting}። {racing} በገበያ ቦታው በኩል መጥተዋል፤ ሌሎች ሱቆችም ተጠይቀዋል።"
    ),
    "Your trial ends in {day}": "የሙከራ ጊዜዎ በ{day} ውስጥ ያልቃል",
    "Your trial has ended": "የሙከራ ጊዜዎ አልቋል",
    "Your trial has ended. Your data is safe and still visible; "
    "subscribe to record new sales and stock again.": (
        "የሙከራ ጊዜዎ አልቋል። መረጃዎ ደህና ነው። እንደገና ለመሸጥ ይክፈሉ።"
    ),
    "Your trial ends in {day}.": "የሙከራ ጊዜዎ በ{day} ውስጥ ያልቃል።",
    "Your subscription has ended": "የደንበኝነት ክፍያዎ ጊዜ አልቋል",
    "Your subscription has ended. Your data is safe and still visible; "
    "pay to record new sales and stock again.": (
        "የከፈሉበት ጊዜ አልቋል። መረጃዎ ደህና ነው። እንደገና ለመሸጥ ይክፈሉ።"
    ),
    "We are checking your payment slip. You can record sales again "
    "as soon as it is confirmed.": (
        "የክፍያ ደረሰኝዎን እያየን ነው። እንዳረጋገጥን እንደገና መሸጥ ይችላሉ።"
    ),
    "We are checking your payment slip. We will tell you when it is confirmed.": (
        "የክፍያ ደረሰኝዎን እያየን ነው። ስናረጋግጥ እንነግርዎታለን።"
    ),
    "We could not confirm your payment. Open your plan to see why, "
    "and send the slip again.": (
        "ክፍያዎን ማረጋገጥ አልቻልንም። ምክንያቱን ለማየት ጥቅልዎን ይክፈቱ። ደረሰኙን እንደገና ይላኩ።"
    ),
    "This business is stopped. Contact Suqe before paying.": (
        "ይህ ሱቅ ቆሟል። ከመክፈልዎ በፊት ሱቄን ያነጋግሩ።"
    ),
    "That plan is not offered for that long. Choose another length.": (
        "ይህ ጥቅል ለዚያ ያህል ጊዜ አይሰጥም። ሌላ ጊዜ ይምረጡ።"
    ),
    "That plan is no longer offered. Choose another.": (
        "ይህ ጥቅል አሁን አይሰጥም። ሌላ ይምረጡ።"
    ),
    "Your last slip is still being checked. We will tell you when it is done.": (
        "የላኩት ደረሰኝ ገና እየታየ ነው። ሲያልቅ እንነግርዎታለን።"
    ),
    "The day you paid cannot be in the future": "የከፈሉበት ቀን ወደፊት ሊሆን አይችልም።",
    "Your payment is confirmed": "ክፍያዎ ተረጋግጧል",
    "Thank you. Your plan is paid until {date}.": "እናመሰግናለን። ጥቅልዎ እስከ {date} ተከፍሏል።",
    "Thank you. Your plan is paid.": "እናመሰግናለን። ጥቅልዎ ተከፍሏል።",
    "We could not confirm your payment": "ክፍያዎን ማረጋገጥ አልቻልንም",
    "Send the slip again from your plan page.": "ደረሰኙን ከጥቅል ገጽዎ እንደገና ይላኩ።",
    "Subscribe to keep recording sales, stock and credit without interruption.": (
        "ሽያጭ፣ ክምችትና ዱቤ ሳይቋረጥ መመዝገብ ለመቀጠል ይክፈሉ።"
    ),
    "Your business data is safe and still visible. Subscribe to record new sales, stock and credit again.": (
        "የሱቅዎ መረጃ ደህና ነው፤ አሁንም ይታያል። አዲስ ሽያጭ፣ ክምችትና ዱቤ እንደገና ለመመዝገብ ይክፈሉ።"
    ),
    "Your business data is safe and still visible. Pay the latest invoice to record new sales, stock and credit again.": (
        "የሱቅዎ መረጃ ደህና ነው፤ አሁንም ይታያል። እንደገና ለመመዝገብ የመጨረሻውን ደረሰኝ ይክፈሉ።"
    ),
    "{amount} ETB": "{amount} ብር",
    # ------------------------------------------------------------------ #
    # The public shop, the marketplace and a customer's proforma link, now
    # that the web shows them in Amharic too
    # ------------------------------------------------------------------ #
    "The marketplace is not taking new requests at the moment. You can still contact a shop directly from its own page.": (
        "ገበያው አሁን አዲስ ጥያቄ አይቀበልም። ሱቁን ከራሱ ገጽ በቀጥታ ማግኘት ይችላሉ።"
    ),
    "Sent to {shops}. Keep this link to see their prices as they answer.": (
        "ለ{shops} ሱቆች ተልኳል። ሲመልሱ ዋጋቸውን ለማየት ይህን ሊንክ ያስቀምጡ።"
    ),
    "Thank you. {shop} will confirm prices and delivery, and your proforma {number} will appear at your link.": (
        "እናመሰግናለን። {shop} ዋጋና ማድረሻን ያረጋግጣሉ። ፕሮፎርማ {number} በሊንክዎ ላይ ይታያል።"
    ),
    "The seller is reviewing your request and will send the priced proforma here.": (
        "ሻጩ ጥያቄዎን እያዩ ነው። ዋጋ የተሰጠበትን ፕሮፎርማ እዚህ ይልካሉ።"
    ),
    "Accept below to confirm your order.": "ትዕዛዝዎን ለማረጋገጥ ከታች ይቀበሉ።",
    "Accept below to confirm your order. Nothing is reserved until the seller confirms.": (
        "ትዕዛዝዎን ለማረጋገጥ ከታች ይቀበሉ። ሻጩ እስኪያረጋግጡ ምንም አይያዝም።"
    ),
    "You accepted this proforma. The seller will contact you about delivery and payment.": (
        "ይህን ፕሮፎርማ ተቀብለዋል። ሻጩ ስለ ማድረሻና ክፍያ ያገኙዎታል።"
    ),
    "You declined this proforma.": "ይህን ፕሮፎርማ አልተቀበሉም።",
    "This order has been completed by the seller.": "ሻጩ ይህን ትዕዛዝ አጠናቀዋል።",
    "The seller found your payment. They will be in touch about collection or delivery.": (
        "ሻጩ ክፍያዎን አግኝተዋል። ስለ መውሰጃ ወይም ማድረሻ ያገኙዎታል።"
    ),
    "The seller found {found} of the {total}. Send the remaining {left} and its slip below.": (
        "ሻጩ ከ{total} {found} አግኝተዋል። ቀሪውን {left} ከደረሰኙ ጋር ከታች ይላኩ።"
    ),
    "Your slip is with the seller. They are checking it against their account.": (
        "ደረሰኝዎ ሻጩ ጋር ነው። በሂሳባቸው እያረጋገጡ ነው።"
    ),
    "The seller could not find your payment. Check the details and send the slip again, or call them.": (
        "ሻጩ ክፍያዎን አላገኙም። ዝርዝሩን አይተው ደረሰኙን እንደገና ይላኩ፤ ወይም ይደውሉላቸው።"
    ),
    "This is a proforma invoice, not a receipt. The seller gives you a receipt when the sale is made.": (
        "ይህ ፕሮፎርማ እንጂ ደረሰኝ አይደለም። ሽያጩ ሲደረግ ሻጩ ደረሰኝ ይሰጥዎታል።"
    ),
    "This is a proforma invoice. It is not a receipt and no payment has been recorded against it.": (
        "ይህ ፕሮፎርማ ነው። ደረሰኝ አይደለም፤ ምንም ክፍያም አልተመዘገበበትም።"
    ),
    "Thank you. The seller has been notified and will confirm your order.": (
        "እናመሰግናለን። ለሻጩ ተነግሯል፤ ትዕዛዝዎን ያረጋግጣሉ።"
    ),
    "Thank you for letting the seller know.": "ለሻጩ ስላሳወቁ እናመሰግናለን።",
    "Sent. The seller will check their account and confirm. Keep your own copy of the slip until they do.": (
        "ተልኳል። ሻጩ ሂሳባቸውን አይተው ያረጋግጣሉ። እስኪያረጋግጡ የደረሰኙን ቅጂ ያስቀምጡ።"
    ),
    # ------------------------------------------------------------------ #
    # Importing products from a spreadsheet, and files
    # ------------------------------------------------------------------ #
    "This file could not be read as a spreadsheet. Save it as .xlsx or .csv and try again.": (
        "ይህ ፋይል አልተነበበም። እንደ .xlsx ወይም .csv አስቀምጠው እንደገና ይሞክሩ።"
    ),
    "The file has no rows": "ፋይሉ ምንም ረድፍ የለውም።",
    "This file has {rows} rows; the limit is {limit}. Split it into smaller files.": (
        "ይህ ፋይል {rows} ረድፎች አሉት፤ ገደቡ {limit} ነው። በትንንሽ ፋይሎች ይክፈሉት።"
    ),
    "This import has already finished": "ይህ ማስገባት ቀድሞ ተጠናቋል።",
    "Unknown import fields: {fields}": "የማይታወቁ ቦታዎች፦ {fields}",
    "Map a column to the product name before continuing": "ከመቀጠልዎ በፊት አንድ አምድ ከዕቃ ስም ጋር ያዛምዱ።",
    "This import has already been applied": "ይህ ማስገባት ቀድሞ ገብቷል።",
    "Validate the import before applying it": "ከማስገባትዎ በፊት ረድፎቹን ይፈትሹ።",
    "{rows} {need} attention. Fix {them}, or re-run allowing rows with problems to be skipped.": (
        "ችግር ያለባቸው ረድፎች አሉ። አስተካክለው እንደገና ይጫኑ፤ ወይም ችግር ያለባቸውን ዘልለው ያስገቡ።"
    ),
    "Unknown storage backend '{backend}'": "ፋይሉን ማስቀመጥ አልተቻለም።",
    "The uploaded file is empty": "የተጫነው ፋይል ባዶ ነው።",
    # ------------------------------------------------------------------ #
    # What sells too cheaply, and raising prices
    # ------------------------------------------------------------------ #
    "This is no longer among your goods.": "ይህ ዕቃ ከዕቃዎችዎ ውስጥ የለም።",
    "Choose at least one price.": "ቢያንስ አንድ ዋጋ ይምረጡ።",
    "Raise at most {most_lines} prices at a time.": "በአንድ ጊዜ ከ{most_lines} ዋጋ በላይ አይጨምሩ።",
    "The same price is in the list twice.": "አንድ ዋጋ ሁለት ጊዜ ገብቷል። አንዱን ያስወግዱ።",
    "The new price must be higher than the price now.": "አዲሱ ዋጋ ከአሁኑ ዋጋ መብለጥ አለበት።",
    "These prices cannot be put back any more.": "እነዚህን ዋጋዎች ወደ ቀድሞው መመለስ አይቻልም።",
    "These prices were raised more than {days} days ago. Change them one by one.": (
        "እነዚህ ዋጋዎች ከተጨመሩ ከ{days} ቀን በላይ ሆኗል። አንድ በአንድ ይቀይሯቸው።"
    ),
}

#: A count and its noun inside a message ("3 items"), in Amharic.  Amharic
#: does not put a noun in the plural after a number.
NOUNS: dict[str, str] = {
    "item": "ዕቃ",
    "items": "ዕቃ",
    "product": "ዕቃ",
    "products": "ዕቃ",
    "day": "ቀን",
    "days": "ቀን",
    "minute": "ደቂቃ",
    "minutes": "ደቂቃ",
    "hour": "ሰዓት",
    "hours": "ሰዓት",
    "proforma request": "ትዕዛዝ",
    "proforma requests": "ትዕዛዝ",
    "return": "ተመላሽ",
    "returns": "ተመላሽ",
    "branch": "ቅርንጫፍ",
    "branches": "ቅርንጫፍ",
    "user": "ተጠቃሚ",
    "users": "ተጠቃሚ",
    "row": "ረድፍ",
    "rows": "ረድፍ",
    "shop": "ሱቅ",
    "shops": "ሱቅ",
    "sale": "ሽያጭ",
    "sales": "ሽያጭ",
}

#: The units goods are counted in, by the same words as in the apps.  One a
#: shop typed for itself has no other name than that.
UNITS: dict[str, str] = {
    "pcs": "ፍሬ",
    "pc": "ፍሬ",
    "piece": "ፍሬ",
    "kg": "ኪ.ግ",
    "g": "ግራም",
    "bag": "ከረጢት",
    "litre": "ሊትር",
    "l": "ሊትር",
    "ml": "ሚ.ሊ",
    "box": "ሳጥን",
    "bottle": "ጠርሙስ",
    "sack": "ጆንያ",
    "pack": "ፓኬት",
    "carton": "ካርቶን",
    "dozen": "ደርዘን",
    "m": "ሜትር",
    "metre": "ሜትር",
    "pair": "ጥንድ",
    "roll": "ጥቅል",
    "quintal": "ኩንታል",
    "can": "ጣሳ",
    "tin": "ጣሳ",
}

#: The few words that fill a hole on their own: a status, a plain noun.
WORDS: dict[str, str] = {
    "requested": "የተጠየቀ",
    "approved": "የተፈቀደ",
    "rejected": "ውድቅ የተደረገ",
    "cancelled": "የተሰረዘ",
    "draft": "ረቂቅ",
    "sent": "የተላከ",
    "accepted": "የተቀበለ",
    "declined": "ውድቅ የተደረገ",
    "expired": "ጊዜው ያለፈ",
    "converted": "ሽያጭ የሆነ",
    "received": "የደረሰ",
    "dispatched": "የተላከ",
    "in_transit": "በመንገድ ላይ",
    "open": "ክፍት",
    "posted": "የተመዘገበ",
    "voided": "የተሰረዘ",
    "A buyer": "ገዢ",
    "users": "ተጠቃሚዎች",
    "user": "ተጠቃሚ",
    "branches": "ቅርንጫፎች",
    "branch": "ቅርንጫፍ",
    "products": "ዕቃዎች",
    "product": "ዕቃ",
    "Customer": "ደንበኛ",
    "Supplier": "አቅራቢ",
    "Category": "የዕቃ ዓይነቱ",
    "telebirr": "ቴሌብር",
    "CBE Birr": "ሲቢኢ ብር",
    "bank transfer": "ባንክ",
}
