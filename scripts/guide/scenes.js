/**
 * What each picture in the guide shows, and how the app gets there.
 *
 * A scene starts from the bottom tabs and is written in the app's English;
 * t() turns each word into the language the phone is speaking.  A scene with
 * `newShop` starts from the sign-in page instead, and opens its own shop; the
 * ones that are `watched` share a shop whose owner's phone reads the bank's
 * messages.
 */

const crypto = require('crypto');

const { sleep, phoneNumber, smsCode } = require('../videos/lib');

/** The year in the numbers of the papers this shop writes. */
const YEAR = new Date().getFullYear();

/** On a form, whose save button keeps to the foot of the screen. */
const FORM = { input: true, lowest: 590 };

/** Opening a shop, and what its owner sees first. */
const open = {
  newShop: true,
  async take(c, { smsLog }) {
    const { phone, t, names } = c;
    const number = phoneNumber();
    // Not the support line under it: the number there is only an example.
    await c.shot('open-sign-in', { ring: [[t('Open a new shop'), { role: 'button' }]], to: { below: t('How to use Suqe'), by: 12 } });
    await c.shot('sign-in-forgot', { ring: [t('Forgot your password?')], from: { above: [t('Phone number or email'), { input: true }], by: 22 }, to: { below: t('I have a code'), by: 4 } });
    await phone.tap(t('Open a new shop'), { role: 'button', wait: 1800 });
    await phone.type(t('Name of the shop'), names.shop, { delay: 5 });
    await phone.type(t('Your name'), names.owner, { delay: 5 });
    await phone.type(t('Mobile number'), number, { delay: 5 });
    await phone.type(t('Choose a password'), 'selam-1234', { delay: 5 });
    await c.shot('open-form', { ring: [[t('Open the shop'), { role: 'button' }]], to: { below: [t('Open the shop'), { role: 'button' }], by: 22 } });
    await phone.tap(t('Open the shop'), { role: 'button', wait: 1800 });
    // Only where new shops confirm their number (a switch in the console).
    if (await phone.find(t('Code from the SMS'), { input: true })) {
      await c.shot('open-code', { to: { below: t('Change the number'), by: 20 } });
      if (!smsLog) throw new Error("The server asks for an SMS code: give --sms-log the API's log");
      await phone.type(t('Code from the SMS'), await smsCode(smsLog, number), { delay: 5 });
    } else {
      process.stdout.write('  (no SMS code asked for: open-code was not taken)\n');
    }
    await phone.waitFor(t('Later'), { role: 'button', exact: true }, 30000);
    await c.shot('open-ready', { from: 215 });
    await phone.tap(t('Later'), { role: 'button', exact: true, wait: 1500 });
    await c.shot('first-steps', { from: { above: t('Getting started'), by: 24 } });
  },
};

/** The five tabs, on a busy shop's Home. */
const home = {
  async take(c) {
    const { phone, t } = c;
    await phone.tab(t('Home'));
    await c.shot('home');
  },
};

/** Adding an item, and its photo. */
const goods = {
  async take(c, { sugar }) {
    const { phone, t, names } = c;
    await c.stock();
    await c.shot('goods-update', { ring: [t('Update stock')], to: 250 });
    await phone.tap(t('Update stock'), { wait: 1500 });
    await c.shot('goods-jobs', { ring: [t('Start selling something new')], from: { above: t('What happened?'), by: 46 } });
    await phone.tap(t('Start selling something new'), { wait: 2000 });
    await phone.type(t('What is it called?'), names.tea, { delay: 5 });
    await phone.reveal(t('Sells for'), FORM);
    await phone.type(t('Sells for'), '45', { delay: 5 });
    await phone.type(t('It costs you'), '35', { delay: 5 });
    await phone.reveal(t('How many do you have now?'), FORM);
    await phone.type(t('How many do you have now?'), '48', { delay: 5 });
    await c.shot('goods-form');
    await phone.back(1500);
    await phone.backToTabs();
    await c.product(names.sugar);
    await phone.chooseFile(t('From your photos'), sugar);
    await sleep(4500);
    await c.shot('goods-photo', { ring: [{ all: [t('Take a photo'), t('From your photos')] }], to: { above: t('Delivery'), by: 8 } });
    await phone.backToTabs();
  },
};

/** A carton of 24, and a pack or a weight at the till. */
const packs = {
  async take(c) {
    const { phone, t, names } = c;
    await c.product(names.water);
    await phone.tap(t('Change its name, unit or kind'), { wait: 2000 });
    await phone.reveal(t('Add a pack'), { lowest: 590 });
    await phone.tap(t('Add a pack'), { wait: 1200 });
    await phone.reveal(t('Pack name'), FORM);
    await phone.type(t('Pack name'), names.carton, { delay: 5 });
    await phone.reveal(t('How many in one?'), FORM);
    await phone.type(t('How many in one?'), '24', { delay: 5 });
    await phone.reveal(t('Price of one'), FORM);
    await phone.type(t('Price of one'), '440', { delay: 5 });
    await phone.reveal(t('Barcode of the pack'), FORM);
    await c.shot('packs-form', { from: { above: t('Packs'), by: 14 } });
    await phone.tap(t('Save the changes'), { role: 'button', wait: 3500 });
    await c.till();
    await phone.type(t('Search or scan a product'), names.water, { delay: 15, wait: 1200 });
    await c.shot('packs-till', { ring: [[names.carton, { role: 'button' }]], to: 300 });
    // The box is found by what is in it: its hint has gone.
    await phone.type(names.water, names.berbere, { delay: 15, wait: 1200 });
    await phone.tap(names.berbere, { wait: 1500 });
    await c.shot('packs-weight');
    await phone.tap(t('Cancel'), { wait: 900 });
  },
};

/** A new price, and the rule that suggests one. */
const prices = {
  async take(c) {
    const { phone, t, names } = c;
    await c.product(names.teff);
    await phone.tap(t('Change price'), { wait: 1500 });
    await phone.type(t('Sells for'), '2900', { delay: 5 });
    await c.shot('price-change', { from: 180, to: 535 });
    await phone.tap(t('Back'), { role: 'button', wait: 900 });
    await c.more('Price rule', 2200);
    await c.shot('price-rule', { to: { below: [t('Save'), { role: 'button', exact: true }], by: 18 } });
    await phone.backToTabs();
  },
};

/** Buying stock, and finding a purchase again. */
const buying = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('Purchases', 2200);
    await phone.tap(t('New purchase'), { wait: 1800 });
    await phone.type(t('What arrived?'), names.sugar, { delay: 15, wait: 1000 });
    await phone.tap(names.sugar, { wait: 1200 });
    await phone.type(t('How many'), '10', { delay: 5 });
    await phone.type(t('Cost each'), '4100', { delay: 5 });
    await phone.tap(t('Who it came from'), { wait: 1000 });
    await phone.tap(names.grain, { wait: 1000 });
    await phone.type(t('Paid now'), '20000', { delay: 5, wait: 1000 });
    await c.shot('buy-form', { from: 50 });
    await phone.tap(t('Add to the shelves'), { role: 'button', wait: 1500 });
    await phone.tap(t('Add it'), { role: 'button', exact: true, wait: 6500 });
    await c.shot('buy-list', { to: { below: `P-${YEAR}-000003`, by: 2 } });
    await phone.backToTabs();
  },
};

/** What is left, and what happened to an item. */
const stock = {
  async take(c) {
    const { phone, t, names } = c;
    await c.stock();
    await c.shot('stock-list', { ring: [t('Needs restocking')], to: 640 });
    await c.product(names.teff);
    await phone.reveal(t('What happened to it'));
    await phone.scroll(400);
    await c.shot('stock-history', { from: { above: t('Where it is'), by: -8 }, to: 632 });
    await phone.backToTabs();
  },
};

/** Counting a shelf, and taking off what broke. */
const counting = {
  async take(c) {
    const { phone, t, names } = c;
    await c.stock();
    await phone.tap(t('Update stock'), { wait: 1500 });
    await phone.tap(t('Count a shelf'), { wait: 2500 });
    // The boxes have no words of their own: each is found by its item's row.
    for (const [name, counted] of [[names.berbere, '30'], [names.cement, '250']]) {
      const row = await phone.waitFor(name);
      await phone.tapAt(313, row.y, 300);
      await c.page.keyboard.type(counted);
      await sleep(500);
    }
    await c.shot('count-shelf', { from: { above: [t('Find a product'), { input: true }], by: 6 } });
    await phone.backToTabs();
    await c.stock();
    await phone.tap(t('Update stock'), { wait: 1500 });
    await phone.tap(t('Something broke or went missing'), { wait: 2200 });
    await phone.tap(t('Broke or went off'), { wait: 900 });
    await phone.reveal(t('Which product?'), FORM);
    await phone.type(t('Which product?'), names.oil, { delay: 15, wait: 1000 });
    await phone.tap(names.oil, { wait: 1000 });
    await phone.type(t('How many'), '1', { delay: 5 });
    await c.shot('count-broken', { from: 50 });
    await phone.back(1200);
    await phone.backToTabs();
  },
};

/** The till: finding, change, paying two ways, and what goes with it. */
const selling = {
  async take(c) {
    const { phone, t, names } = c;
    await c.till();
    await phone.type(t('Search or scan a product'), names.pasta.slice(0, 3), { delay: 30, wait: 1200 });
    await c.shot('sell-search', { ring: [names.pasta], to: 300 });
    await phone.tap(names.pasta, { wait: 900 });
    await phone.plus(names.pasta);
    await phone.tap('500.00', { wait: 900 });
    await c.shot('sell-change', { ring: ['500.00'], from: { above: [t('Search or scan a product'), { input: true }], by: 18 } });
    await phone.tap(t('Split the payment'), { wait: 1000 });
    await phone.type(t('Received'), '100', { delay: 5, wait: 900 });
    await c.shot('sell-split', { from: 330 });
    await phone.tap(t('Remove this payment'), { wait: 900 });
    await phone.type(t('Received'), '150', { delay: 5, wait: 700 });
    await phone.tap(t('Complete sale · {total}').split(' · ')[0], { role: 'button', wait: 6000 });
  },
};

/** A receipt, and goods coming back. */
const receipts = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('Sales', 2500);
    await c.shot('sales-list', { to: 345 });
    await phone.tapAt(180, 330, 2500);
    await c.shot('receipt', { ring: [t('Copy the receipt')], to: { below: t('This is not a tax receipt.'), by: 14 } });
    await phone.reveal(t('Take goods back'));
    await phone.tap(t('Take goods back'), { wait: 2200 });
    await phone.tap(t('All|every one'), { exact: true, wait: 900 });
    await phone.reveal(t('Why it is coming back'), FORM);
    await phone.type(t('Why it is coming back'), names.why, { delay: 5 });
    await c.shot('return');
    await phone.back(1200);
    await phone.backToTabs();
  },
};

/** No internet: the line at the top, and what is waiting. */
const offline = {
  async take(c) {
    const { phone, t, names } = c;
    await c.till();
    const api = '**/api/v1/**';
    await c.context.route(api, (route) => route.abort());
    await c.add(names.pasta);
    await phone.tap(t('Complete sale · {total}').split(' · ')[0], { role: 'button', wait: 6500 });
    await c.shot('offline-line', { to: 250 });
    await c.more('Waiting to sync', 1800);
    await c.shot('offline-waiting', { to: 200 });
    await c.context.unroute(api);
    await phone.tap(t('Try now'), { wait: 3500 });
    await phone.backToTabs();
  },
};

/** A new customer. */
const customers = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('Customers', 2200);
    await phone.tap(t('Add'), { exact: true, wait: 1500 });
    await phone.type(t('Their name'), names.customer, { delay: 5 });
    await phone.type(t('Phone number'), '0900 00 00 21', { delay: 5 });
    await c.shot('customer-form', { to: { below: [t('Phone number'), { input: true }], by: 8 } });
    await phone.backToTabs();
  },
};

/**
 * Selling on credit, then being paid; a debt from the paper notebook, and a
 * polite reminder with the customer's own page. One scene, so the same sum
 * is on the customer in every picture, and somebody says they have paid,
 * which goes above the credit list, only at the end.
 */
const credit = {
  async take(c, files) {
    const { phone, t, names } = c;
    await c.till();
    await c.add(names.teff);
    await phone.type(t('Received'), '0', { delay: 5, wait: 900 });
    await phone.tap(t('Choose'), { exact: true, wait: 1500 });
    await phone.tap(names.hana, { wait: 1500 });
    await phone.tap(t('No due date'), { wait: 1200 });
    await phone.tap(t('In 7 days'), { wait: 1200 });
    await c.shot('credit-sale', { from: { above: [t('Received'), { input: true }], by: 14 }, to: 645 });
    await phone.tap(t('Complete sale · {total}').split(' · ')[0], { role: 'button', wait: 6000 });
    await c.more('Receivables', 2500);
    // The first four: which numbers they have depends on what was sold before.
    const [, , , fourth] = new Set((await phone.texts()).join(' ').match(/CR-\d{4}-\d{6}/g));
    await c.shot('credit-list', { ring: [[t('Overdue'), { role: 'button' }]], to: { below: fourth, by: 2 } });
    await phone.tap(names.yonas, { wait: 2500 });
    await phone.tap(t('Take a payment'), { role: 'button', wait: 1500 });
    await phone.type(t('How much'), '5000', { delay: 5, wait: 700 });
    await c.shot('credit-pay', { from: 325 });
    await phone.tapAt(180, 60, 1200);
    await phone.backToTabs();

    await c.more('Receivables', 2500);
    await phone.tap(t('Write an old debt'), { wait: 1800 });
    await phone.tap(names.hana, { wait: 1800 });
    await phone.type(t('How much?'), '850', { delay: 5 });
    await phone.type(t('What for'), names.whatFor, { delay: 5 });
    await c.shot('old-debt');
    await phone.backToTabs();
    await reminding(c, files);
  },
};

/** The page of one customer. */
async function openCustomer(c, name) {
  const { phone, t } = c;
  await c.more('Customers', 2200);
  await phone.type(t('Name, phone or business'), name, { delay: 15, wait: 1200 });
  await phone.tap(name, { wait: 2500 });
}

/** What the shop writes to somebody who owes, what they see, and what they say. */
async function reminding(c, { shop, web }) {
  const { phone, t, names } = c;
  await openCustomer(c, names.hana);
  await c.shot('customer-page', { to: 520 });
  await phone.tap(t('Send a reminder'), { role: 'button', wait: 2500 });
  await c.shot('remind-message', {
    ring: [{ all: [[t('SMS'), { role: 'button' }], [t('Telegram'), { role: 'button', bottom: true }]] }],
    from: { above: t('Write to {name}', { name: names.hana }), by: 34 },
    to: { below: t('You send it yourself. Suqe sends nothing to your customers.'), by: 14 },
  });
  await phone.tapAt(180, 40, 1200);
  await phone.backToTabs();

  const ask = await ownerOf(c, shop);
  const pageOf = async (name) => {
    const { items } = await ask('GET', `/customers?q=${encodeURIComponent(name)}`);
    return (await ask('POST', `/customers/${items[0].id}/page`)).link;
  };
  if (web) {
    // The server says the address its customers know; the page is served here.
    await c.webShot('their-page', web + new URL(await pageOf(names.hana)).pathname, { to: '.debt-page > .card' });
  } else {
    process.stdout.write('  (no --web: their-page was not taken)\n');
  }

  await ask('POST', `/public/debts/${(await pageOf(names.yonas)).split('/').pop()}/paid`, {
    number: 'DLS7T4N8RW', amount: '5000',
  });
  await openCustomer(c, names.yonas);
  const note = t('Look in your account first. “It came” takes it off what they owe.');
  await phone.reveal(note);
  await c.shot('debt-claim', {
    ring: [{ all: [[t('It came'), { role: 'button' }], [t('It did not come'), { role: 'button' }]] }],
    from: { above: t('They say they paid'), by: 30 },
    to: { below: note, by: 24 },
  });
  await phone.backToTabs();

  await c.more('Where customers pay', 2200);
  await phone.tap(t('Add an account'), { role: 'button', wait: 1800 });
  await phone.type(t('Account number'), '1000 0000 0000 0', { delay: 5 });
  await c.shot('pay-to', { from: { above: [t('Add an account'), { exact: true }], by: 34 } });
  await phone.tapAt(180, 40, 1200);
  await phone.backToTabs();
}

/** The shop's owner on another phone: what they ask of the server, by themselves. */
async function ownerOf(c, shop) {
  let token = null;
  const ask = async (method, what, body) => {
    const answer = await fetch(`${c.api}${what}`, {
      method,
      headers: {
        'Content-Type': 'application/json',
        'Accept-Language': c.language,
        ...(token && { Authorization: `Bearer ${token}` }),
      },
      body: body && JSON.stringify(body),
    });
    if (!answer.ok) throw new Error(`${method} ${what}: ${answer.status} ${await answer.text()}`);
    return answer.json();
  };
  token = (await ask('POST', '/auth/login', { phone: shop.phone, password: shop.password })).access_token;
  return ask;
}

/** What the shop owes a supplier. */
const suppliers = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('Suppliers', 2500);
    await phone.tap(names.grain, { wait: 2500 });
    await c.shot('supplier', { to: { below: `CR-${YEAR}-000001`, by: 6 } });
    await phone.backToTabs();
  },
};

/** An expense, and where the money goes. */
const expenses = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('Expenses', 2500);
    await phone.tap(t('Add an expense'), { wait: 1800 });
    await phone.tap(t('Transport and loading'), { wait: 700 });
    await phone.type(t('How much?'), '350', { delay: 5 });
    await c.shot('expense-form', { to: { above: [t('Paid to (optional)'), { input: true }], by: 8 } });
    await phone.reveal(t('Save expense'), { role: 'button' });
    await phone.tap(t('Save expense'), { role: 'button', wait: 6500 });
    await phone.tap(t('This month'), { wait: 1800 });
    await c.shot('expense-where');
    await phone.backToTabs();
  },
};

/**
 * Of the day's five items at [branch], one to be short of, and how many of
 * it there should be.  Which five come is chance: one that no other scene
 * sells is best, with enough of them to be short.
 */
async function oneToMiss(c, ask, branch) {
  const { branches: [{ items }] } = await ask('GET', `/stock/spot-check?branch_id=${branch.id}`);
  const levels = (await ask('GET', `/stock/levels?branch_id=${branch.id}&limit=200`)).items;
  const all = items.map((item) => ({
    ...item,
    // Of its two names the app shows the one in its own letters.
    said: [item.name, item.local_name].find((name) => name && /[\u1200-\u137f]/.test(name) === (c.language === 'am')) ?? item.name,
    inBooks: Number(levels.find((level) => level.variant_id === item.variant_id).quantity),
  }));
  const enough = all.filter((item) => !item.pack && item.inBooks > 9);
  const missed = enough.find((item) => !Object.values(c.names).includes(item.name)) ?? enough[0];
  return { missed, isFirst: missed === all[0], others: all.filter((item) => item !== missed) };
}

/** The five items the app picks each day: a number typed, and two missing. */
const five = {
  async take(c, { shop }) {
    const { phone, t, names } = c;
    const ask = await ownerOf(c, shop);
    const main = (await ask('GET', '/auth/session')).branches.find((branch) => branch.name === names.main);
    await c.more('Count five items', 2500);
    await phone.reveal(t('Begin'), { role: 'button' });
    await phone.tap(t('Begin'), { role: 'button', wait: 2500 });
    const { missed, isFirst } = await oneToMiss(c, ask, main);
    await phone.reveal(missed.said);
    // The first of them is open already.
    if (!isFirst) await phone.tap(missed.said, { wait: 1500 });
    const save = [t('Save'), { role: 'button', exact: true }];
    for (const time of [1, 2]) {
      await phone.reveal(t('How many are there?'), { input: true, lowest: 560 });
      await phone.type(t('How many are there?'), String(missed.inBooks - 2), { delay: 5 });
      if (time === 1) await c.shot('five-count', { ring: [save], from: { above: missed.said, by: 82 }, to: { below: save, by: 60 } });
      await phone.tap(save[0], { ...save[1], wait: 2500 });
    }
    await phone.reveal(t('What happened to it'));
    await c.shot('five-missing', { from: { above: missed.said, by: 0 }, to: { below: t('What happened to it'), by: 16 } });
    await phone.backToTabs();
  },
};

/** The drawer, counted a hundred birr short. */
const closing = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('End of day', 2500);
    await phone.reveal(t('In the drawer this morning'), { input: true, lowest: 560 });
    await phone.type(t('In the drawer this morning'), '1000', { delay: 5, wait: 1200 });
    const expected = Number((await phone.figureAfter(t('Should be in the drawer'))).replace(/,/g, ''));
    await phone.reveal(t('Counted now'), { input: true, lowest: 560 });
    await phone.type(t('Counted now'), (expected - 100).toFixed(2), { delay: 5 });
    await c.shot('day-count', { from: { above: t('The drawer at {branch}', { branch: names.main }), by: -8 } });
    await phone.reveal(t('Save the count'), { role: 'button' });
    await phone.tap(t('Save the count'), { role: 'button', wait: 3500 });
    await c.shot('day-short', { from: { above: t('The drawer at {branch}', { branch: names.main }), by: -8 }, to: { below: [t('In the drawer this morning'), { input: true }], by: 4 } });
    await phone.backToTabs();
  },
};

/** What the owner's phone does, from here: ask the server with its own key. */
async function ownersPhone(c, shop, method, what, body) {
  const answer = await fetch(`${c.api}/payment-check/phone${what}`, {
    method,
    headers: { 'Content-Type': 'application/json', 'X-Phone-Key': shop.phone_key },
    body: body && JSON.stringify(body),
  });
  if (!answer.ok) throw new Error(`The owner's phone was told ${answer.status}: ${await answer.text()}`);
}

/**
 * How the day went, in one answer, and having it come on Telegram.  Before
 * the till's scene: that one stops the owner's phone.
 */
const evening = {
  watched: true,
  async take(c, { shop, telegram }) {
    const { phone, t, names } = c;
    if (!telegram) {
      process.stdout.write('  (no --telegram: the evening message was not taken)\n');
      return;
    }
    const ask = await ownerOf(c, shop);
    // Past the hour it comes at, the day is over: "sold today", not "so far".
    await ask('PATCH', '/evening-message', { send_at: 17 * 60 });
    // The drawer is counted, a hundred birr short.
    const { today } = await ask('GET', '/evening-message/day');
    const main = (await ask('GET', '/auth/session')).branches.find((branch) => branch.name === names.main);
    const drawer = await ask('GET', `/reports/cash-day?day=${today}&branch_id=${main.id}`);
    await ask('PUT', '/reports/cash-day/count', {
      day: today, branch_id: main.id, opening_float: '1000',
      counted: String(1000 + Number(drawer.cash_in) - Number(drawer.cash_out) - 100),
    });
    // So are the five items, and two of one are gone.
    await ask('POST', '/stock/spot-check', { branch_id: main.id });
    const { missed, others } = await oneToMiss(c, ask, main);
    const count = (item, counted, tries) => ask('PUT', `/stock/spot-check/items/${item.id}`, { counted: String(counted), tries });
    for (const item of others) await count(item, item.inBooks, 0);
    for (const tries of [0, 1]) await count(missed, missed.inBooks - 2, tries);

    await c.more('Evening message', 2500);
    const connect = [t('Connect Telegram'), { role: 'button' }];
    await phone.reveal(...connect);
    const answered = c.context.waitForEvent('response', (one) => one.url().endsWith('/evening-message/code'));
    await phone.tap(connect[0], { ...connect[1], wait: 2500 });
    const { code } = await (await answered).json();
    await c.shot('evening-connect', {
      ring: [[t('Open Telegram'), { role: 'button' }]],
      from: { above: t('Tap the button below. Telegram opens.'), by: 66 },
      to: { below: t('Is Telegram on another phone?'), by: 14 },
    });

    // What that button does on a phone with Telegram on it.
    const chat = `${telegram}/chat/${crypto.randomInt(1e6, 1e9)}`;
    await fetch(chat, { method: 'POST', body: JSON.stringify({ text: `/start ${code}`, name: names.boss }) });
    await phone.waitFor(t('Telegram is connected'), {}, 12000);
    await phone.tap(t('Got it'), { role: 'button', wait: 2500 });

    const page = `${chat.replace('/chat/', '/?chat=')}&last=1&clock=20:00`;
    await c.webShot('evening-telegram', page, { to: '.said:not(.mine)', tall: 1400 });

    // Opened anew, it begins at the top, with the answer.
    await phone.backToTabs();
    await c.more('Evening message', 2500);
    const { lines } = await ask('GET', '/evening-message/day');
    await c.shot('evening-answer', {
      ring: [lines.find((line) => line.place === 'cash' && line.kind === 'look').text],
    });
    await phone.backToTabs();

    await ask('PATCH', '/evening-message', { send_at: 20 * 60 });
    await c.more('Evening message', 2500);
    await phone.reveal(t('Its language'));
    await c.shot('evening-when', {
      ring: [t('When it comes')],
      from: { above: t('On Telegram every evening'), by: 12 },
      to: { below: t('Its language'), by: 60 },
    });
    await phone.backToTabs();
  },
};

/**
 * The till waiting for the money, the money coming in, and the evening; then
 * the owner's phone is stopped, for the page as a new owner finds it.
 */
const paycheck = {
  watched: true,
  async take(c, { shop }) {
    const { phone, t, names } = c;
    await c.till();
    await c.add(names.teff);
    await phone.tap(t('Cash'), { role: 'button', wait: 900 });
    await phone.tap(t('Telebirr'), { wait: 900 });
    await phone.tap(t('Complete sale · {total}').split(' · ')[0], { role: 'button', wait: 1500 });
    await phone.waitFor(t('Waiting for the money'));
    // Its first line; the bank of whoever paid may be called the same.
    const sheet = { above: [t('Telebirr'), { exact: true }], by: 20 };
    await c.shot('paycheck-wait', { from: sheet });
    await ownersPhone(c, shop, 'POST', '/arrivals', {
      arrivals: [{
        bank: 'telebirr', amount: 2800, payer_name: 'MARTA BEKELE', payer_number: '7730',
        reference: 'DLS6K2P7QX', received_at: new Date().toISOString(),
        fingerprint: crypto.randomBytes(16).toString('hex'),
      }],
    });
    // It is there for two seconds, then the sale is saved.
    await phone.waitFor(t('The money is in'));
    await c.shot('paycheck-in', { from: sheet, settle: 250 });
    await phone.waitFor(t('Nothing added yet'));

    await c.more('End of day', 2500);
    await phone.reveal(t('Money that came in'));
    await phone.tap(t('Money that came in'), { wait: 2500 });
    await c.shot('paycheck-evening', { ring: ['SAMUEL GIRMA'], to: { below: [t('With a sale'), { bottom: true }], by: 26 } });
    await phone.backToTabs();

    await ownersPhone(c, shop, 'DELETE', '');
    await c.more('Payment check', 2500);
    await phone.reveal(t('Get the owner’s app'));
    const get = [t('Get the owner’s app'), { role: 'button' }];
    await c.shot('paycheck-app', { ring: [get], to: { below: get, by: 26 } });
    await phone.scroll(500);
    await c.shot('paycheck-number', { ring: [t('Ask for the payment number')], from: { above: [t('At the till'), { exact: true }], by: 14 }, to: { below: t('Ask for the payment number'), by: 16 } });
    await phone.backToTabs();
  },
};

/** This month's figures. */
const reports = {
  async take(c) {
    const { phone, t } = c;
    await c.more('Reports', 2500);
    await phone.tap(t('This month'), { wait: 2500 });
    await c.shot('report', { to: { below: t('Came back: {amount}').split('{')[0], by: 8 } });
    await phone.backToTabs();
  },
};

/** The online shop's page in the app. */
const online = {
  async take(c) {
    const { phone, t } = c;
    await phone.tab(t('Shop'));
    await sleep(1200);
    await c.shot('shop', { ring: [t('Copy the link')], to: { below: [t('New proforma'), { role: 'button' }], by: 14 } });
  },
};

/** An order to price, and one whose customer says they have paid. */
const orders = {
  async take(c) {
    const { phone, t, names } = c;
    await phone.tab(t('Shop'));
    await phone.reveal(names.hotel);
    await phone.tap(names.hotel, { wait: 2500 });
    await c.shot('order', { ring: [[t('Confirm the prices and send'), { role: 'button' }]] });
    await phone.backToTabs();
    await phone.reveal(names.betelhem);
    await phone.tap(names.betelhem, { wait: 2500 });
    await phone.reveal(t('See the slip'));
    await c.shot('order-paid', { ring: [t('See the slip'), [t('It arrived'), { exact: true }]], from: { above: t('Proof of payment'), by: -10 }, to: { below: t('Not found'), by: 30 } });
    await phone.backToTabs();
  },
};

/** A proforma written from the counter. */
const proforma = {
  async take(c) {
    const { phone, t, names } = c;
    await phone.tab(t('Shop'));
    await phone.tap(t('New proforma'), { wait: 1800 });
    await phone.tap(t('Choose the customer'), { wait: 1500 });
    await phone.tap(names.hana, { wait: 1500 });
    await phone.type(t('Search for a product'), names.cement, { delay: 15, wait: 1200 });
    await phone.tap(names.cement, { wait: 1500 });
    await phone.tap(names.cement, { wait: 1200 });
    await phone.type(t('How many?'), '100', { delay: 5 });
    await phone.tap(t('Set'), { role: 'button', exact: true, wait: 1200 });
    await c.shot('proforma-form', { from: { above: t('For whom?'), by: -8 }, to: { below: t('Tap a line to change how many.'), by: 60 } });
    await phone.tap(t('Prepare the proforma'), { role: 'button', wait: 3000 });
    await phone.tap(t('Confirm the prices and send'), { role: 'button', wait: 6000 });
    await c.shot('proforma-sent', { ring: [t('Copy the customer’s link'), t('Telegram')], from: 50, to: { below: t('Telegram'), by: 40 } });
    await phone.backToTabs();
  },
};

/** A new worker, and the code to give them. */
const workers = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('Staff', 2500);
    await phone.tap(t('Add a worker'), { role: 'button', wait: 1500 });
    await phone.type(t('Their name'), names.worker, { delay: 5 });
    await phone.type(t('Their phone number'), phoneNumber(), { delay: 5 });
    await c.shot('worker-form', { from: 90 });
    await phone.tap(t('Add, and get the code'), { role: 'button', wait: 3000 });
    await c.shot('worker-code', { from: { above: t('Copy the message'), by: 280 }, to: { below: [t('Done'), { role: 'button' }], by: 40 } });
    await phone.tap(t('Done'), { role: 'button', wait: 1500 });
    await phone.backToTabs();
  },
};

/** One branch asking another for goods. */
const branches = {
  async take(c) {
    const { phone, t } = c;
    await c.stock();
    await phone.tap(t('Update stock'), { wait: 1500 });
    await phone.tap(t('Move between branches'), { wait: 2500 });
    await c.shot('branch-allow', { ring: [[t('Allow'), { role: 'button', exact: true }]], to: { below: [t('Allow'), { role: 'button', exact: true }], by: 26 } });
    await phone.backToTabs();
  },
};

/** The shop's details and its rules. */
const details = {
  async take(c) {
    const { phone, t } = c;
    await c.more('Shop details', 2800);
    await c.shot('details');
    await phone.reveal(t('Show related items at the till'));
    await c.shot('details-rules', { to: 690 });
    await phone.backToTabs();
  },
};

/**
 * Choosing a plan and paying for it — without the prices or the accounts to
 * pay into.  Both are set in the console and change, and nobody should ever
 * send money to an account they saw in a picture.
 */
const plan = {
  async take(c) {
    const { phone, t } = c;
    await c.more('Subscription', 2800);
    await c.shot('plan', { to: { below: t('1 year'), by: 4 } });
    await phone.reveal(t('Choose this plan'));
    await phone.tap(t('Choose this plan'), { wait: 2000 });
    await phone.reveal(t('Send the slip'), { role: 'button' });
    await c.shot('plan-pay', { from: { above: t('Take a photo'), by: 74 }, to: { below: [t('Send the slip'), { role: 'button' }], by: 14 } });
    await phone.backToTabs();
  },
};

/** Where everything else is, and signing out. */
const more = {
  async take(c) {
    const { phone, t } = c;
    await phone.tab(t('More'));
    await phone.reveal(t('How to use Suqe'));
    await c.shot('more-help', { ring: [t('How to use Suqe')], from: { above: t('Waiting to sync'), by: 4 }, to: { below: t('How to use Suqe'), by: 12 } });
  },
};

/**
 * Steel bought at more than it sells for, and a whole kind of goods raised.
 * The last scene of all: no other picture shows what is bought here.
 */
const dearer = {
  async take(c) {
    const { phone, t, names } = c;
    await c.more('Purchases', 2200);
    await phone.tap(t('New purchase'), { wait: 1800 });
    await phone.type(t('What arrived?'), names.steel, { delay: 15, wait: 1000 });
    await phone.tap(names.steel, { wait: 1200 });
    await phone.type(t('How many'), '50', { delay: 5 });
    await phone.type(t('Cost each'), '850', { delay: 5 });
    await phone.tap(t('Add to the shelves'), { role: 'button', wait: 1500 });
    await phone.tap(t('Add it'), { role: 'button', exact: true, wait: 4000 });
    await c.shot('price-warning', {
      ring: [[t('Change to {price}', { price: '1,090' }), { role: 'button' }]],
      to: { below: t('Leave it'), by: 26 },
    });
    await phone.tap(t('Later'), { role: 'button', exact: true, wait: 1500 });
    await c.more('Prices to look at', 2500);
    // Teff came with its transport to pay, so its kind is named here as well.
    const kind = t('All of {kind}', { kind: names.food });
    await phone.reveal(kind);
    await phone.tap(kind, { wait: 2500 });
    await phone.tap('+5%', { wait: 2000 });
    // Sugar, whose price the government sets, stays as it is.
    await phone.tap(names.sugar, { wait: 900 });
    await c.shot('price-raise', { ring: [{ all: ['+3%', '+10%', [t('Other'), { exact: true }]] }, names.sugar] });
    await phone.backToTabs();
  },
};

module.exports = {
  open, home, goods, packs, prices, buying, stock, counting, five, selling, receipts, offline,
  customers, credit, suppliers, expenses, closing, evening, paycheck, reports, online, orders, proforma,
  workers, branches, details, plan, more, dearer,
};
