# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2025 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'backtrace'
require 'donce'
require 'eth'
require 'faraday'
require 'loog'
require 'random-port'
require 'shellwords'
require 'threads'
require 'typhoeus'
require_relative '../../lib/erc20/fake_wallet'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2025 Yegor Bugayenko
# License:: MIT
class TestFakeWallet < ERC20::Test
  def test_checks_gas_estimate
    refute_nil(
      ERC20::FakeWallet.new.gas_estimate(
        '0xEB2fE8872A6f1eDb70a2632Effffffffffffffff',
        '0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1',
        44_000
      )
    )
  end

  def test_checks_gas_price
    refute_nil(ERC20::FakeWallet.new.gas_price)
  end

  def test_checks_fake_balance
    w = ERC20::FakeWallet.new
    a = '0xEB2fE8872A6f1eDb70a2632Effffffffffffffff'
    b = w.balance(a)
    refute_nil(b)
    assert_equal(42_000_000, b)
    assert_includes(w.history, { method: :balance, result: b, address: a })
  end

  def test_checks_preset_fake_balance
    w = ERC20::FakeWallet.new
    a = '0xEB2fE8872A6f1eDb70a2632Effffffffeefbbfaa'
    b = 55_555
    w.set_balance(a, b)
    assert_equal(b, w.balance(a))
  end

  def test_checks_fake_eth_balance
    a = '0xEB2fE8872A6f1eDb70a2632Ebbffffff66fff77f'
    w = ERC20::FakeWallet.new
    b = w.eth_balance(a)
    refute_nil(b)
    assert_equal(77_000_000_000_000_000, b)
    assert_includes(w.history, { method: :eth_balance, result: b, address: a })
  end

  def test_checks_preset_fake_eth_balance
    a = '0xEB2fE8872A6f1eDb70a2632Eff88fff99fff33ff'
    w = ERC20::FakeWallet.new
    b = 33_333
    w.set_eth_balance(a, b)
    assert_equal(b, w.eth_balance(a))
  end

  def test_reads_token_balance_across_address_cases
    wallet = ERC20::FakeWallet.new
    address = "0x#{'Ab' * 20}"
    wallet.set_balance(address, 17)
    assert_equal(17, wallet.balance(address.downcase))
    wallet.set_balance(address.downcase, 0)
    assert_equal(0, wallet.balance(address))
  end

  def test_reads_eth_balance_across_address_cases
    wallet = ERC20::FakeWallet.new
    address = "0x#{'Ab' * 20}"
    wallet.set_eth_balance(address, 23)
    assert_equal(23, wallet.eth_balance(address.downcase))
    wallet.set_eth_balance(address.downcase, 0)
    assert_equal(0, wallet.eth_balance(address))
  end

  def test_keeps_balances_separate_by_address
    wallet = ERC20::FakeWallet.new
    first = "0x#{'Ab' * 20}"
    other = "0x#{'Ab' * 19}Ac"
    wallet.set_balance(first, 17)
    wallet.set_eth_balance(other, 23)
    assert_equal(42_000_000, wallet.balance(other.downcase))
    assert_equal(77_000_000_000_000_000, wallet.eth_balance(first.downcase))
  end

  def test_reads_sum_of_payment
    assert_predicate(
      ERC20::FakeWallet.new.sum_of('0xcf0598d640d4bea3367e6af28a08c54342a39156afd292a31453778e4755945d'), :positive?
    )
  end

  def test_returns_host
    assert_equal('example.com', ERC20::FakeWallet.new.host)
  end

  def test_pays_fake_money
    priv = '81a9b2114d53731ecc84b261ef6c0387dde34d5907fe7b441240cc21d61bf80a'
    address = '0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1'
    w = ERC20::FakeWallet.new
    amount = 555_000
    txn = w.pay(priv, address, amount, limit: 66_000, price: 777)
    assert_equal(66, txn.length)
    assert_match(/^0x[a-f0-9]{64}$/, txn)
    assert_equal(ERC20::FakeWallet::TXN_HASH, txn)
    assert_includes(w.history, { method: :pay, result: txn, priv:, address:, amount:, limit: 66_000, price: 777 })
  end

  def test_pays_fake_eths
    txn = ERC20::FakeWallet.new.eth_pay(
      '81a9b2114d53731ecc84b261ef6c0387dde34d5907fe7b441240cc21d61bf80a',
      '0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1',
      555
    )
    assert_equal(66, txn.length)
    assert_match(/^0x[a-f0-9]{64}$/, txn)
  end

  def test_returns_gas_price_in_wei
    assert_operator(
      ERC20::FakeWallet.new.gas_price, :>=, ERC20::Wallet::GAS_PRICE_TIP,
      'A price in wei cannot be below the tip that the real wallet always adds'
    )
  end

  def test_rejects_a_malformed_address
    assert_match(
      /Invalid format of the address/,
      assert_raises(ArgumentError) { ERC20::FakeWallet.new.balance('garbage') }.message,
      'A malformed address cannot have a balance, the real wallet never reports one'
    )
  end

  def test_rejects_a_negative_amount
    assert_match(
      /must be a positive Integer/,
      assert_raises(ArgumentError) do
        ERC20::FakeWallet.new.pay(
          '81a9b2114d53731ecc84b261ef6c0387dde34d5907fe7b441240cc21d61bf80a',
          '0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1', -5
        )
      end.message,
      'A negative payment cannot be recorded as if it were sent'
    )
  end

  def test_rejects_a_nil_private_key
    assert_match(
      /Private key can't be nil/,
      assert_raises(ArgumentError) do
        ERC20::FakeWallet.new.eth_pay(nil, '0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1', 5)
      end.message,
      'A payment without a private key cannot look successful'
    )
  end

  def test_complains_like_the_real_wallet
    assert_equal(
      assert_raises(ArgumentError) do
        ERC20::Wallet.new(host: 'example.com', log: Loog::NULL).balance('0xdead')
      end.message,
      assert_raises(ArgumentError) { ERC20::FakeWallet.new.balance('0xdead') }.message,
      'The fake wallet cannot complain about a broken address in its own words'
    )
  end

  def test_accepts_a_subscription_id
    crashes = []
    daemon =
      Thread.new do
        ERC20::FakeWallet.new.accept(
          Primitivo.new(['0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1']), Primitivo.new([]),
          delay: 0.1, subscription_id: 42
        ) { |event| event }
      rescue StandardError => e
        crashes.append(e.message)
      end
    daemon.join(1)
    daemon.kill
    assert_empty(crashes, 'The subscription ID that the real wallet takes cannot be refused by the fake one')
  end

  def test_rejects_a_broken_address_at_runtime
    addresses = Primitivo.new(['0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1'])
    crashes = []
    daemon =
      Thread.new do
        ERC20::FakeWallet.new.accept(addresses, Primitivo.new([]), delay: 0.1) { |event| event }
      rescue StandardError => e
        crashes.append(e.message)
      end
    addresses.append('garbage')
    wait_for(10) { !crashes.empty? }
    daemon.kill
    daemon.join(30)
    assert_match(
      /Invalid format of the address/, crashes.first,
      'An address that arrives later cannot be monitored silently'
    )
  end

  def test_accepts_payments_on_hardhat
    active = Primitivo.new([])
    addresses = Primitivo.new(['0xfadef8ba4a5d709a2bf55b7a8798c9b438c640c1'])
    event = nil
    daemon =
      Thread.new do
        ERC20::FakeWallet.new.accept(addresses, active, delay: 0.1) do |e|
          event = e
        end
      rescue StandardError => e
        fake_loog.error(Backtrace.new(e))
      end
    wait_for { !active.to_a.empty? }
    wait_for { !event.nil? }
    daemon.kill
    daemon.join(30)
    refute_nil(event)
  end
end
