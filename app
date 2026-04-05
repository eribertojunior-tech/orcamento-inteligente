import React, { useState, useMemo, useEffect } from 'react';
import { Plus, Trash2, TrendingUp, TrendingDown, DollarSign, AlertCircle, PieChart as PieChartIcon, Wallet, Settings, Calendar, Edit2, CheckCircle, Clock, X, CreditCard, Sparkles, Bot, Upload, Download } from 'lucide-react';
import { initializeApp } from 'firebase/app';
import { getAuth, signInAnonymously, signInWithCustomToken, onAuthStateChanged } from 'firebase/auth';
import { getFirestore, collection, doc, setDoc, deleteDoc, onSnapshot, writeBatch } from 'firebase/firestore';

// --- CONFIGURAÇÕES E FUNÇÕES AUXILIARES ---
const INITIAL_INCOME_CATEGORIES = ['Salário', 'Freelance', 'Rendimentos', 'Vendas', 'Outros'];
const INITIAL_EXPENSE_CATEGORIES = ['Aluguel', 'Supermercado', 'Luz', 'Água', 'Gás', 'Internet', 'Transporte', 'Lazer', 'Saúde', 'Educação', 'Outros'];

const BASE_CATEGORY_COLORS = {
  'Aluguel': '#ef4444', 'Supermercado': '#f97316', 'Luz': '#eab308', 'Água': '#3b82f6', 
  'Gás': '#8b5cf6', 'Internet': '#ec4899', 'Transporte': '#6366f1', 'Lazer': '#14b8a6', 
  'Saúde': '#f43f5e', 'Educação': '#10b981', 'Outros': '#94a3b8'
};

// Gera uma cor baseada no nome da categoria para categorias personalizadas
const stringToColor = (str) => {
  let hash = 0;
  for (let i = 0; i < str.length; i++) hash = str.charCodeAt(i) + ((hash << 5) - hash);
  return `hsl(${Math.abs(hash) % 360}, 70%, 50%)`;
};

const getCategoryColor = (cat) => BASE_CATEGORY_COLORS[cat] || stringToColor(cat);

const PAYMENT_METHODS = ['Pix', 'Dinheiro', 'Cartão de Débito', 'Cartão de Crédito', 'Transferência'];

const formatCurrency = (val) => new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' }).format(val);
const getMonthYear = (isoDate) => isoDate.substring(0, 7); // Retorna YYYY-MM
const formatMonthName = (yyyyMM) => {
  const [year, month] = yyyyMM.split('-'); // Correção: yyyyMM em vez de yyyMM
  const date = new Date(year, parseInt(month) - 1, 1);
  return date.toLocaleDateString('pt-BR', { month: 'short', year: 'numeric' }).replace('.', '');
};

// Dados de exemplo com datas relativas ao mês atual
const getInitialTransactions = () => {
  const now = new Date();
  const currMonth = now.toISOString();
  return [
    { id: 1, type: 'income', category: 'Salário', amount: 5000, description: 'Salário do mês', date: currMonth, status: 'paid', paymentMethod: null },
    { id: 2, type: 'expense', category: 'Aluguel', amount: 1500, description: 'Aluguel do apto', date: currMonth, status: 'paid', paymentMethod: 'Transferência' },
    { id: 3, type: 'expense', category: 'Supermercado', amount: 850, description: 'Compras da quinzena', date: currMonth, status: 'paid', paymentMethod: 'Cartão de Crédito' },
    { id: 4, type: 'expense', category: 'Luz', amount: 180, description: 'Conta de energia', date: currMonth, status: 'pending', paymentMethod: 'Pix' },
  ];
};

// --- COMPONENTE DO GRÁFICO DE PIZZA ---
const DonutChart = ({ data }) => {
  const total = data.reduce((sum, item) => sum + item.value, 0);
  let cumulativePercent = 0;
  
  if (total === 0) {
    return (
      <div className="flex flex-col items-center justify-center h-48 text-gray-400">
        <PieChartIcon size={48} className="mb-2 opacity-20" />
        <p className="text-sm">Sem despesas no período</p>
      </div>
    );
  }

  return (
    <div className="relative w-48 h-48 mx-auto">
      <svg viewBox="0 0 42 42" className="w-full h-full transform -rotate-90 overflow-visible">
        {data.map((item) => {
          const percent = (item.value / total) * 100;
          const strokeDasharray = `${percent} ${100 - percent}`;
          const strokeDashoffset = 100 - cumulativePercent;
          cumulativePercent += percent;

          return (
            <circle key={item.name} cx="21" cy="21" r="15.91549430918954"
              fill="transparent" stroke={item.color} strokeWidth="6"
              strokeDasharray={strokeDasharray} strokeDashoffset={strokeDashoffset}
              className="transition-all duration-500 ease-in-out hover:opacity-80" strokeLinecap="round"
            />
          );
        })}
      </svg>
      <div className="absolute inset-0 flex flex-col items-center justify-center">
        <span className="text-xs text-gray-500 font-medium uppercase tracking-wider">Total</span>
        <span className="text-lg font-bold text-gray-800">{formatCurrency(total)}</span>
      </div>
    </div>
  );
};

// --- INTEGRAÇÃO GEMINI API ---
const callGeminiAPI = async (prompt, systemInstruction = null, expectJson = false) => {
  const apiKey = ""; // A chave é injetada nativamente pelo ambiente de execução
  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-09-2025:generateContent?key=${apiKey}`;
  
  const payload = {
    contents: [{ parts: [{ text: prompt }] }],
  };
  
  if (systemInstruction) {
    payload.systemInstruction = { parts: [{ text: systemInstruction }] };
  }
  
  if (expectJson) {
    payload.generationConfig = { responseMimeType: "application/json" };
  }

  let retries = 5;
  let delay = 1000;
  
  while (retries > 0) {
    try {
      const response = await fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload)
      });
      
      if (!response.ok) throw new Error(`HTTP Error: ${response.status}`);
      
      const data = await response.json();
      const text = data.candidates?.[0]?.content?.parts?.[0]?.text;
      
      if (!text) throw new Error("No response text from Gemini");
      
      return expectJson ? JSON.parse(text) : text;
    } catch (error) {
      retries--;
      if (retries === 0) {
        console.error("Gemini API Error:", error);
        throw error;
      }
      await new Promise(resolve => setTimeout(resolve, delay));
      delay *= 2;
    }
  }
};

// --- INICIALIZAÇÃO FIREBASE ---
const firebaseConfig = {
  apiKey: "AIzaSyB3VcJTcCkDrI1vZAiL3HQ5mM0ayhxRrCk",
  authDomain: "meu-orcamento-app-2b8a1.firebaseapp.com",
  projectId: "meu-orcamento-app-2b8a1",
  storageBucket: "meu-orcamento-app-2b8a1.firebasestorage.app",
  messagingSenderId: "27175105303",
  appId: "1:27175105303:web:b7a6b265062cab0c51bd52",
  measurementId: "G-EXB3TQJPLC"
};
const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app);
const appId = typeof __app_id !== 'undefined' ? __app_id : 'default-app-id';

// --- COMPONENTE PRINCIPAL (APP) ---
export default function App() {
  // ESTADOS DE USUÁRIO E CARREGAMENTO
  const [user, setUser] = useState(null);
  const [loadingData, setLoadingData] = useState(true);

  // ESTADOS PRINCIPAIS
  const [transactions, setTransactions] = useState([]);
  const [incomeCategories, setIncomeCategories] = useState(INITIAL_INCOME_CATEGORIES);
  const [expenseCategories, setExpenseCategories] = useState(INITIAL_EXPENSE_CATEGORIES);
  
  // ESTADOS DO FILTRO DE MESES
  const [selectedMonths, setSelectedMonths] = useState([getMonthYear(new Date().toISOString())]);

  // ESTADOS DO FORMULÁRIO DE ADIÇÃO
  const [type, setType] = useState('expense');
  const [category, setCategory] = useState(INITIAL_EXPENSE_CATEGORIES[0]);
  const [amount, setAmount] = useState('');
  const [description, setDescription] = useState('');
  const [date, setDate] = useState(new Date().toISOString().split('T')[0]);
  const [isRecurring, setIsRecurring] = useState(false);
  const [status, setStatus] = useState('paid');
  const [paymentMethod, setPaymentMethod] = useState(PAYMENT_METHODS[3]); // Default: Cartão de Crédito

  // ESTADOS DE IA (GEMINI)
  const [smartInput, setSmartInput] = useState('');
  const [isAddingSmart, setIsAddingSmart] = useState(false);
  const [smartStatus, setSmartStatus] = useState('');
  const [aiInsights, setAiInsights] = useState(null);
  const [isAnalyzing, setIsAnalyzing] = useState(false);
  const [isImporting, setIsImporting] = useState(false);

  // ESTADOS DOS MODAIS
  const [isCategoryModalOpen, setIsCategoryModalOpen] = useState(false);
  const [editingTransaction, setEditingTransaction] = useState(null);

  // --- FIREBASE SETUP E SINCRONIZAÇÃO ---
  useEffect(() => {
    const initAuth = async () => {
      try {
        if (typeof __initial_auth_token !== 'undefined' && __initial_auth_token) {
          await signInWithCustomToken(auth, __initial_auth_token);
        } else {
          await signInAnonymously(auth);
        }
      } catch (error) {
        console.error("Erro de Autenticação:", error);
      }
    };
    initAuth();
    
    const unsubscribe = onAuthStateChanged(auth, (u) => {
      setUser(u);
      if (!u) setLoadingData(false);
    });
    return () => unsubscribe();
  }, []);

  useEffect(() => {
    if (!user) return;
    
    const txRef = collection(db, 'artifacts', appId, 'users', user.uid, 'transactions');
    const prefRef = collection(db, 'artifacts', appId, 'users', user.uid, 'preferences');

    const unsubTx = onSnapshot(txRef, (snapshot) => {
      const txs = [];
      snapshot.forEach(doc => txs.push({ id: doc.id, ...doc.data() }));
      setTransactions(txs);
      setLoadingData(false);
    }, (err) => {
      console.error("Erro ao ler transações:", err);
      setLoadingData(false);
    });

    const unsubPref = onSnapshot(prefRef, (snapshot) => {
      snapshot.forEach(docSnap => {
        if (docSnap.id === 'settings') {
          const data = docSnap.data();
          if (data.incomeCategories) setIncomeCategories(data.incomeCategories);
          if (data.expenseCategories) setExpenseCategories(data.expenseCategories);
        }
      });
    }, (err) => console.error("Erro ao ler preferências:", err));

    return () => { unsubTx(); unsubPref(); };
  }, [user]);

  const savePreferences = async (newIncomes, newExpenses) => {
    if (!user) return;
    await setDoc(doc(db, 'artifacts', appId, 'users', user.uid, 'preferences', 'settings'), {
      incomeCategories: newIncomes,
      expenseCategories: newExpenses
    }, { merge: true });
  };

  // --- DERIVAÇÃO DE DADOS (FILTROS E CÁLCULOS) ---
  const allAvailableMonths = useMemo(() => {
    const months = new Set(transactions.map(t => getMonthYear(t.date)));
    months.add(getMonthYear(new Date().toISOString())); // Garante o mês atual
    return Array.from(months).sort().reverse();
  }, [transactions]);

  const filteredTransactions = useMemo(() => {
    return transactions
      .filter(t => selectedMonths.includes(getMonthYear(t.date)))
      .sort((a, b) => new Date(b.date) - new Date(a.date));
  }, [transactions, selectedMonths]);

  const { totalIncome, totalExpensesPaid, totalExpensesPending, balance, expensesByCategory, creditCardTotal } = useMemo(() => {
    let income = 0;
    let expensesPaid = 0;
    let expensesPending = 0;
    let creditCardExpenses = 0;
    const categoryTotals = {};

    filteredTransactions.forEach(t => {
      if (t.type === 'income') {
        if (t.status === 'paid') income += t.amount;
      } else {
        if (t.status === 'paid') expensesPaid += t.amount;
        else expensesPending += t.amount;
        
        if (t.paymentMethod === 'Cartão de Crédito') {
          creditCardExpenses += t.amount;
        }
        
        // Gráfico mostra a soma de tudo (pago + pendente) para o orçamento real do mês
        categoryTotals[t.category] = (categoryTotals[t.category] || 0) + t.amount;
      }
    });

    const chartData = Object.keys(categoryTotals)
      .map(cat => ({ name: cat, value: categoryTotals[cat], color: getCategoryColor(cat) }))
      .sort((a, b) => b.value - a.value);

    return {
      totalIncome: income,
      totalExpensesPaid: expensesPaid,
      totalExpensesPending: expensesPending,
      creditCardTotal: creditCardExpenses,
      balance: income - expensesPaid, // Saldo considera apenas o que já foi recebido e pago
      expensesByCategory: chartData
    };
  }, [filteredTransactions]);

  const isOverBudget = (totalExpensesPaid + totalExpensesPending) > totalIncome && totalIncome > 0;

  // --- FUNÇÕES DE TRANSAÇÃO (COM CLOUD STORAGE) ---
  const handleAddTransaction = async (e) => {
    e.preventDefault();
    if (!amount || isNaN(amount) || amount <= 0 || !user) return;

    const baseDate = new Date(date);
    // Ajuste de fuso horário para não mudar o dia
    baseDate.setMinutes(baseDate.getMinutes() + baseDate.getTimezoneOffset());

    const limit = isRecurring ? 12 : 1;
    const newMonths = [];

    for (let i = 0; i < limit; i++) {
      const txDate = new Date(baseDate);
      txDate.setMonth(txDate.getMonth() + i);
      
      const newTxRef = doc(collection(db, 'artifacts', appId, 'users', user.uid, 'transactions'));
      
      await setDoc(newTxRef, {
        type,
        category,
        amount: parseFloat(amount),
        description: isRecurring && i > 0 ? `${description} (${i+1}/12)` : description || 'Sem descrição',
        date: txDate.toISOString(),
        paymentMethod: type === 'expense' ? paymentMethod : null,
        status: (isRecurring && i > 0) ? 'pending' : status,
        createdAt: new Date().toISOString()
      });
      
      newMonths.push(getMonthYear(txDate.toISOString()));
    }

    // Garantir que os novos meses gerados estejam visíveis no seletor
    if (isRecurring) {
      setSelectedMonths(prev => Array.from(new Set([...prev, ...newMonths])));
    }

    setAmount('');
    setDescription('');
    setIsRecurring(false);
  };

  const handleDeleteTransaction = async (id) => {
    if (!user) return;
    await deleteDoc(doc(db, 'artifacts', appId, 'users', user.uid, 'transactions', id));
  };

  const handleToggleStatus = async (id, currentStatus) => {
    if (!user) return;
    await setDoc(doc(db, 'artifacts', appId, 'users', user.uid, 'transactions', id), {
      status: currentStatus === 'paid' ? 'pending' : 'paid'
    }, { merge: true });
  };

  const handleUpdateTransaction = async (e) => {
    e.preventDefault();
    if (!user || !editingTransaction) return;
    
    await setDoc(doc(db, 'artifacts', appId, 'users', user.uid, 'transactions', editingTransaction.id), {
      amount: editingTransaction.amount,
      date: editingTransaction.date,
      description: editingTransaction.description,
      paymentMethod: editingTransaction.paymentMethod || null
    }, { merge: true });
    
    setEditingTransaction(null);
  };

  // --- FUNÇÕES DE CATEGORIA ---
  const handleTypeChange = (newType) => {
    setType(newType);
    setCategory(newType === 'income' ? incomeCategories[0] : expenseCategories[0]);
  };

  // --- FUNÇÃO DE EXPORTAÇÃO PARA EXCEL (CSV) ---
  const handleExportExcel = () => {
    if (!transactions || transactions.length === 0) {
      alert("Não há dados para exportar.");
      return;
    }

    // Cabeçalhos das colunas
    const headers = ["Data", "Tipo", "Categoria", "Descrição", "Método de Pagamento", "Valor (R$)", "Situação"];
    const csvRows = [];
    
    // Adiciona os cabeçalhos
    csvRows.push(headers.join(";"));

    // Ordena as transações das mais recentes para as mais antigas
    const sortedTxs = [...transactions].sort((a, b) => new Date(b.date) - new Date(a.date));

    // Preenche as linhas
    sortedTxs.forEach(tx => {
      const dataFormatada = new Date(tx.date).toLocaleDateString('pt-BR');
      const tipo = tx.type === 'income' ? 'Receita' : 'Despesa';
      const categoria = tx.category;
      const descricao = `"${tx.description.replace(/"/g, '""')}"`; // Escapa aspas para evitar quebras de coluna no Excel
      const metodo = tx.paymentMethod || '-';
      const valor = tx.amount.toFixed(2).replace('.', ','); // Troca ponto por vírgula para o Excel entender como número no Brasil
      const situacao = tx.status === 'paid' ? 'Pago/Recebido' : 'Pendente';

      const row = [dataFormatada, tipo, categoria, descricao, metodo, valor, situacao];
      csvRows.push(row.join(";"));
    });

    // Junta as linhas com quebra de linha
    const csvString = csvRows.join("\n");
    
    // Cria um Blob com formato UTF-8 e o caracter BOM (\uFEFF) para forçar o Excel a ler acentos corretamente
    const blob = new Blob(["\uFEFF" + csvString], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    
    // Cria um link temporário e dispara o download
    const link = document.createElement("a");
    link.href = url;
    link.setAttribute("download", `Relatorio_Orcamento_${new Date().toISOString().split('T')[0]}.csv`);
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
  };

  // --- FUNÇÃO DE IMPORTAÇÃO DE CSV ---
  const handleFileUpload = async (event) => {
    const file = event.target.files[0];
    if (!file || !user) return;

    setIsImporting(true);
    const reader = new FileReader();
    
    reader.onload = async (e) => {
      try {
        const text = e.target.result;
        const lines = text.split('\n').map(line => line.trim()).filter(line => line);
        
        if (lines.length === 0) throw new Error("Arquivo vazio");
        
        const header = lines[0].toLowerCase();
        
        // Ignorar a aba/ficheiro de transferências
        if (header.includes('conta origem') || header.includes('conta destino')) {
          alert("ℹ️ O ficheiro de Transferências foi ignorado com sucesso, conforme solicitado.");
          setIsImporting(false);
          event.target.value = '';
          return;
        }

        // Pular a primeira linha se for cabeçalho
        let startIndex = 0;
        if (header.includes('data')) {
          startIndex = 1;
        }

        const newTxs = [];
        const newIncCats = new Set(incomeCategories);
        const newExpCats = new Set(expenseCategories);
        const newMonthsList = [];

        for (let i = startIndex; i < lines.length; i++) {
          // Separador de colunas (ignora vírgulas dentro de aspas duplas, caso existam)
          let row = [];
          let inQuotes = false;
          let currentStr = '';
          for (let char of lines[i]) {
            if (char === '"') {
              inQuotes = !inQuotes;
            } else if (char === ',' && !inQuotes) {
              row.push(currentStr);
              currentStr = '';
            } else {
              currentStr += char;
            }
          }
          row.push(currentStr);

          // Precisamos de pelo menos Data, Descrição, Valor, Conta, Situação e Categoria
          if (row.length < 6) continue;

          const dateStr = row[0].trim();
          const descStr = row[1].trim().replace(/^"|"$/g, '');
          const valStr = row[2].trim();
          const statusStr = row[4].trim().toLowerCase();
          const catStr = row[5].trim().replace(/^"|"$/g, '');

          // Ignorar se a categoria indicar que é uma transferência interna
          if (catStr.toLowerCase().includes('transferência') || catStr.toLowerCase().includes('transferencia')) {
            continue;
          }

          // Parser de Data (DD/MM/YYYY) para ISO
          const dateParts = dateStr.split('/');
          if (dateParts.length !== 3) continue;
          const isoDate = new Date(`${dateParts[2]}-${dateParts[1]}-${dateParts[0]}T12:00:00Z`).toISOString();
          newMonthsList.push(getMonthYear(isoDate));

          // Parser de Valor
          const rawVal = parseFloat(valStr);
          if (isNaN(rawVal)) continue;

          // Inferência Automática de Receita (+) vs Despesa (-)
          const txType = rawVal >= 0 ? 'income' : 'expense';
          const amountValue = Math.abs(rawVal);
          
          // Status
          const txStatus = (statusStr === 'paga' || statusStr === 'pago') ? 'paid' : 'pending';
          const txCategory = catStr || 'Outros';

          // Atualizar Categorias Automáticas
          if (txType === 'income') newIncCats.add(txCategory);
          else newExpCats.add(txCategory);

          newTxs.push({
            type: txType,
            category: txCategory,
            amount: amountValue,
            description: descStr,
            date: isoDate,
            paymentMethod: null,
            status: txStatus,
            createdAt: new Date().toISOString()
          });
        }

        // 1. Atualizar Categorias no Firebase se houve mudanças
        const updatedIncCats = Array.from(newIncCats);
        const updatedExpCats = Array.from(newExpCats);
        
        if (updatedIncCats.length !== incomeCategories.length || updatedExpCats.length !== expenseCategories.length) {
          await savePreferences(updatedIncCats, updatedExpCats);
          setIncomeCategories(updatedIncCats);
          setExpenseCategories(updatedExpCats);
        }

        // 2. Salvar Transações no Firebase em Lotes (Batches de 500 para segurança)
        const chunks = [];
        for (let i = 0; i < newTxs.length; i += 500) {
          chunks.push(newTxs.slice(i, i + 500));
        }
        
        for (const chunk of chunks) {
          const batch = writeBatch(db);
          for (const tx of chunk) {
            const ref = doc(collection(db, 'artifacts', appId, 'users', user.uid, 'transactions'));
            batch.set(ref, tx);
          }
          await batch.commit();
        }

        // 3. Atualizar Meses Visíveis no Filtro
        setSelectedMonths(prev => Array.from(new Set([...prev, ...newMonthsList])));
        
        // Finalizar
        alert(`✅ Sucesso! ${newTxs.length} transações foram importadas com sucesso do seu arquivo CSV.`);

      } catch (err) {
        console.error("Erro na importação:", err);
        alert("⚠️ Erro ao importar o arquivo. Certifique-se de que é um CSV válido com as colunas corretas.");
      } finally {
        setIsImporting(false);
        event.target.value = ''; // Limpar o campo de upload
      }
    };
    
    reader.readAsText(file);
  };

  // --- FUNÇÕES DE IA ---
  const handleSmartEntry = async () => {
    if (!smartInput.trim() || !user) return;
    setIsAddingSmart(true);
    setSmartStatus('');
    try {
      const sysPrompt = `Você é um assistente financeiro. Extraia os dados da transação do texto do usuário e retorne APENAS um objeto JSON válido.
      Categorias de Receita válidas: ${incomeCategories.join(', ')}.
      Categorias de Despesa válidas: ${expenseCategories.join(', ')}.
      Métodos de pagamento válidos: ${PAYMENT_METHODS.join(', ')}.
      O JSON DEVE ter as exatas chaves em inglês: { "type": "income" ou "expense", "amount": número, "category": "nome exato da categoria aplicável", "description": "descrição breve", "paymentMethod": "método aplicável" }.
      Se não conseguir inferir um método de pagamento para despesas, use "Pix". Se for receita, omita ou use null.`;
      
      const result = await callGeminiAPI(smartInput, sysPrompt, true);
      
      if (result && result.amount && result.category && result.type) {
        const newTxRef = doc(collection(db, 'artifacts', appId, 'users', user.uid, 'transactions'));
        await setDoc(newTxRef, {
          type: result.type,
          category: result.category,
          amount: parseFloat(result.amount),
          description: result.description || smartInput,
          date: new Date().toISOString(),
          status: 'paid', // Assumimos pago ao lançar livremente
          paymentMethod: result.type === 'expense' ? (result.paymentMethod || 'Pix') : null,
          createdAt: new Date().toISOString()
        });
        
        setSmartInput('');
        setSmartStatus('Sucesso! Transação adicionada.');
        setTimeout(() => setSmartStatus(''), 3000);
      } else {
        setSmartStatus('Não entendi a transação. Tente ser mais claro!');
      }
    } catch (error) {
      console.error(error);
      setSmartStatus('Erro ao processar com a IA. Tente novamente.');
    } finally {
      setIsAddingSmart(false);
    }
  };

  const handleGetInsights = async () => {
    setIsAnalyzing(true);
    try {
      const dataToAnalyze = {
        receitas: totalIncome,
        despesasPagas: totalExpensesPaid,
        despesasPendentes: totalExpensesPending,
        saldo: balance,
        gastosPorCategoria: expensesByCategory
      };
      
      const prompt = `Analise este resumo financeiro mensal e dê exatos 2 conselhos diretos, amigáveis e muito práticos em Português do Brasil para melhorar a saúde financeira ou economizar. Use emojis relevantes. Dados do usuário: ${JSON.stringify(dataToAnalyze)}`;
      
      const result = await callGeminiAPI(prompt);
      setAiInsights(result);
    } catch (error) {
      setAiInsights("Não foi possível gerar a análise neste momento. Verifique se a sua sessão está ativa e tente novamente.");
    } finally {
      setIsAnalyzing(false);
    }
  };

  const toggleMonthFilter = (monthStr) => {
    if (selectedMonths.includes(monthStr)) {
      if (selectedMonths.length > 1) { // Previne remover o último mês
        setSelectedMonths(selectedMonths.filter(m => m !== monthStr));
      }
    } else {
      setSelectedMonths([...selectedMonths, monthStr]);
    }
  };

  if (loadingData) {
    return (
      <div className="min-h-screen bg-slate-50 flex flex-col items-center justify-center font-sans p-4 text-center">
        <div className="animate-spin rounded-full h-12 w-12 border-t-4 border-b-4 border-indigo-600 mb-6"></div>
        <h2 className="text-2xl font-bold text-slate-800 mb-2">A Ligar à Nuvem</h2>
        <p className="text-slate-500 font-medium max-w-sm">A sincronizar as suas informações financeiras de forma segura...</p>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-slate-50 p-4 md:p-8 font-sans text-slate-800">
      <div className="max-w-6xl mx-auto space-y-6">
        
        {/* CABEÇALHO */}
        <header className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h1 className="text-3xl font-bold text-slate-900 flex items-center gap-2">
              <Wallet className="text-indigo-600" />
              Orçamento Inteligente
            </h1>
            <p className="text-slate-500 mt-1">Planeamento de 12 meses e gestão de fluxo de caixa.</p>
          </div>
          <div className="flex flex-wrap gap-2">
            <button 
              onClick={handleExportExcel}
              className="flex items-center gap-2 bg-slate-900 hover:bg-slate-800 text-white px-4 py-2 rounded-lg font-medium transition-colors shadow-sm"
              title="Baixar relatório em formato Excel (CSV)"
            >
              <Download size={18} />
              Exportar
            </button>
            <label className={`flex items-center gap-2 bg-emerald-50 border border-emerald-200 hover:bg-emerald-100 text-emerald-700 px-4 py-2 rounded-lg font-medium transition-colors shadow-sm ${isImporting ? 'cursor-wait opacity-70' : 'cursor-pointer'}`}>
              {isImporting ? <Clock size={18} className="animate-spin" /> : <Upload size={18} />}
              Importar CSV
              <input type="file" accept=".csv" className="hidden" onChange={handleFileUpload} disabled={isImporting} />
            </label>
            <button 
              onClick={() => setIsCategoryModalOpen(true)}
              className="flex items-center gap-2 bg-white border border-slate-200 hover:bg-slate-50 text-slate-700 px-4 py-2 rounded-lg font-medium transition-colors shadow-sm"
            >
              <Settings size={18} />
              Gerir Categorias
            </button>
          </div>
        </header>

        {/* FILTRO DE MESES */}
        <div className="bg-white p-4 rounded-xl shadow-sm border border-slate-100">
          <div className="flex items-center gap-2 mb-3 text-sm font-medium text-slate-600">
            <Calendar size={16} /> <span>Filtrar Período (Selecione um ou mais meses):</span>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {selectedMonths.map(month => (
              <button
                key={month}
                onClick={() => toggleMonthFilter(month)}
                className="flex items-center gap-1 px-4 py-1.5 rounded-full text-sm font-medium transition-all bg-indigo-600 text-white shadow-md hover:bg-indigo-700"
                title="Clique para remover"
              >
                {formatMonthName(month)}
                {selectedMonths.length > 1 && <X size={14} className="ml-1 opacity-70" />}
              </button>
            ))}
            
            <div className="ml-2 flex items-center border border-slate-200 rounded-full px-3 py-1 bg-slate-50 hover:bg-slate-100 transition-colors">
              <span className="text-sm text-slate-500 mr-2">Adicionar mês:</span>
              <input 
                type="month" 
                className="bg-transparent text-sm outline-none font-medium text-slate-700 cursor-pointer"
                onChange={(e) => {
                  if (e.target.value && !selectedMonths.includes(e.target.value)) {
                    setSelectedMonths([...selectedMonths, e.target.value]);
                  }
                }}
              />
            </div>
          </div>
        </div>

        {/* ALERTA DE ORÇAMENTO ESTOURADO */}
        {isOverBudget && (
          <div className="bg-red-50 border-l-4 border-red-500 p-4 rounded-r-lg flex items-start gap-3 shadow-sm animate-pulse">
            <AlertCircle className="text-red-500 flex-shrink-0 mt-0.5" size={20} />
            <div>
              <h3 className="text-red-800 font-semibold">Alerta de Orçamento!</h3>
              <p className="text-red-700 text-sm">As despesas totais (pagas + pendentes) excedem as receitas neste período. Reveja as contas a pagar!</p>
            </div>
          </div>
        )}

        {/* CARDS DE RESUMO */}
        <div className="grid grid-cols-1 md:grid-cols-3 lg:grid-cols-5 gap-4">
          <div className="bg-white p-5 rounded-2xl shadow-sm border border-slate-100">
            <div className="flex items-center gap-3 mb-2">
              <div className="p-2 bg-emerald-100 text-emerald-600 rounded-lg"><TrendingUp size={20} /></div>
              <p className="text-sm text-slate-500 font-medium">Receitas</p>
            </div>
            <p className="text-2xl font-bold text-slate-800">{formatCurrency(totalIncome)}</p>
          </div>

          <div className="bg-white p-5 rounded-2xl shadow-sm border border-slate-100">
            <div className="flex items-center gap-3 mb-2">
              <div className="p-2 bg-red-100 text-red-600 rounded-lg"><CheckCircle size={20} /></div>
              <p className="text-sm text-slate-500 font-medium">Despesas Pagas</p>
            </div>
            <p className="text-2xl font-bold text-slate-800">{formatCurrency(totalExpensesPaid)}</p>
          </div>

          <div className="bg-white p-5 rounded-2xl shadow-sm border border-slate-100">
            <div className="flex items-center gap-3 mb-2">
              <div className="p-2 bg-orange-100 text-orange-600 rounded-lg"><Clock size={20} /></div>
              <p className="text-sm text-slate-500 font-medium">Pendentes</p>
            </div>
            <p className="text-2xl font-bold text-orange-600">{formatCurrency(totalExpensesPending)}</p>
          </div>

          <div className="bg-white p-5 rounded-2xl shadow-sm border border-indigo-100 relative overflow-hidden">
            <div className="absolute -right-4 -top-4 text-indigo-50 opacity-50"><CreditCard size={80} /></div>
            <div className="flex items-center gap-3 mb-2 relative z-10">
              <div className="p-2 bg-indigo-100 text-indigo-600 rounded-lg"><CreditCard size={20} /></div>
              <p className="text-sm text-slate-500 font-medium">No Cartão</p>
            </div>
            <p className="text-2xl font-bold text-slate-800 relative z-10">{formatCurrency(creditCardTotal)}</p>
          </div>

          <div className={`p-5 rounded-2xl shadow-sm border transition-colors ${balance < 0 ? 'bg-red-600 border-red-700 text-white' : 'bg-slate-900 border-slate-800 text-white'}`}>
            <div className="flex items-center gap-3 mb-2">
              <div className={`p-2 rounded-lg ${balance < 0 ? 'bg-red-500/50' : 'bg-slate-800'}`}><DollarSign size={20} /></div>
              <p className={`text-sm font-medium ${balance < 0 ? 'text-red-100' : 'text-slate-300'}`}>Saldo Efetivo</p>
            </div>
            <p className="text-2xl font-bold">{formatCurrency(balance)}</p>
          </div>
        </div>

        {/* INSIGHTS DE IA */}
        <div className="bg-gradient-to-r from-indigo-50 to-purple-50 p-6 rounded-2xl border border-indigo-100 shadow-sm relative overflow-hidden">
          <div className="absolute -right-4 -top-4 text-indigo-100 opacity-30"><Sparkles size={100} /></div>
          <div className="relative z-10 flex flex-col md:flex-row md:items-center justify-between gap-4">
            <div>
              <h2 className="text-lg font-bold text-indigo-900 flex items-center gap-2">
                <Bot className="text-indigo-600" /> Consultor Financeiro IA ✨
              </h2>
              <p className="text-sm text-indigo-700 mt-1">
                Deixe a inteligência artificial analisar seus gastos e dar dicas personalizadas para o período selecionado.
              </p>
            </div>
            <button 
              onClick={handleGetInsights} 
              disabled={isAnalyzing}
              className="whitespace-nowrap flex items-center justify-center gap-2 bg-indigo-600 hover:bg-indigo-700 disabled:bg-indigo-400 text-white px-5 py-2.5 rounded-lg font-medium transition-colors shadow-sm"
            >
              {isAnalyzing ? <span className="animate-pulse">Analisando...</span> : <><Sparkles size={18} /> Gerar Análise</>}
            </button>
          </div>
          
          {aiInsights && (
            <div className="mt-4 p-4 bg-white/80 backdrop-blur rounded-xl border border-indigo-100 text-slate-700 text-sm leading-relaxed relative z-10 shadow-sm">
              <button onClick={() => setAiInsights(null)} className="absolute top-3 right-3 text-slate-400 hover:text-slate-600"><X size={16} /></button>
              {aiInsights.split('\n').map((para, i) => para && <p key={i} className="mb-2 last:mb-0">{para}</p>)}
            </div>
          )}
        </div>

        {/* ÁREA CENTRAL: FORMULÁRIO E GRÁFICO */}
        <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
          
          {/* FORMULÁRIO DE ADIÇÃO */}
          <div className="lg:col-span-2 bg-white rounded-2xl shadow-sm border border-slate-100 p-6 flex flex-col gap-6">
            
            {/* ADIÇÃO INTELIGENTE (IA) */}
            <div className="p-4 bg-slate-50 border border-slate-200 rounded-xl relative shadow-sm">
              <div className="flex justify-between items-start mb-3">
                <h3 className="font-bold text-slate-800 flex items-center gap-2">
                  <Sparkles size={16} className="text-indigo-600" /> Adição Mágica 
                </h3>
                <span className="text-xs bg-indigo-100 text-indigo-700 px-2 py-0.5 rounded-full font-medium">Gemini IA</span>
              </div>
              <div className="flex gap-2">
                <input 
                  type="text" 
                  value={smartInput}
                  onChange={(e) => setSmartInput(e.target.value)}
                  onKeyDown={(e) => e.key === 'Enter' && handleSmartEntry()}
                  placeholder="Ex: Paguei 120 de internet no Pix hoje..." 
                  className="flex-1 p-3 bg-white border border-slate-300 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 outline-none" 
                />
                <button 
                  onClick={handleSmartEntry}
                  disabled={isAddingSmart || !smartInput.trim()}
                  className="bg-slate-900 hover:bg-slate-800 disabled:bg-slate-400 text-white px-4 py-3 rounded-lg font-medium transition-colors flex items-center gap-2"
                >
                  {isAddingSmart ? <Clock size={18} className="animate-spin" /> : <Plus size={18} />}
                  <span className="hidden sm:inline">Adicionar</span>
                </button>
              </div>
              <div className="flex items-center justify-between mt-2">
                <p className="text-xs text-slate-500">A IA descobre a categoria, valor e método automaticamente.</p>
                {smartStatus && <p className={`text-xs font-bold ${smartStatus.includes('Sucesso') ? 'text-emerald-600' : 'text-red-500'}`}>{smartStatus}</p>}
              </div>
            </div>

            <div className="relative flex items-center py-2">
              <div className="flex-grow border-t border-slate-200"></div>
              <span className="flex-shrink-0 mx-4 text-slate-400 text-xs font-medium uppercase tracking-wider">Ou registre manualmente</span>
              <div className="flex-grow border-t border-slate-200"></div>
            </div>
            
            <form onSubmit={handleAddTransaction} className="space-y-5">
              <div className="flex gap-4 p-1 bg-slate-100 rounded-lg w-full max-w-md">
                <button type="button" onClick={() => handleTypeChange('expense')} className={`flex-1 py-2 text-sm font-medium rounded-md transition-all ${type === 'expense' ? 'bg-white text-red-600 shadow-sm' : 'text-slate-500 hover:text-slate-700'}`}>
                  Despesa
                </button>
                <button type="button" onClick={() => handleTypeChange('income')} className={`flex-1 py-2 text-sm font-medium rounded-md transition-all ${type === 'income' ? 'bg-white text-emerald-600 shadow-sm' : 'text-slate-500 hover:text-slate-700'}`}>
                  Receita
                </button>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                <div>
                  <label className="block text-sm font-medium text-slate-600 mb-1">Categoria</label>
                  <select value={category} onChange={(e) => setCategory(e.target.value)} className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none">
                    {(type === 'income' ? incomeCategories : expenseCategories).map(cat => (
                      <option key={cat} value={cat}>{cat}</option>
                    ))}
                  </select>
                </div>
                <div>
                  <label className="block text-sm font-medium text-slate-600 mb-1">Valor (R$)</label>
                  <input type="number" step="0.01" min="0.01" required value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="0,00" className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none" />
                </div>
                <div>
                  <label className="block text-sm font-medium text-slate-600 mb-1">Data</label>
                  <input type="date" required value={date} onChange={(e) => setDate(e.target.value)} className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none" />
                </div>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                <div>
                  <label className="block text-sm font-medium text-slate-600 mb-1">Descrição</label>
                  <input type="text" value={description} onChange={(e) => setDescription(e.target.value)} placeholder="Ex: Compra do mês" className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none" />
                </div>
                <div>
                  <label className="block text-sm font-medium text-slate-600 mb-1">Status Inicial</label>
                  <select value={status} onChange={(e) => setStatus(e.target.value)} className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none">
                    <option value="paid">Pago / Recebido</option>
                    <option value="pending">Pendente (A pagar / A receber)</option>
                  </select>
                </div>
              </div>

              {type === 'expense' && (
                <div>
                  <label className="block text-sm font-medium text-slate-600 mb-1">Método de Pagamento</label>
                  <select value={paymentMethod} onChange={(e) => setPaymentMethod(e.target.value)} className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none">
                    {PAYMENT_METHODS.map(method => (
                      <option key={method} value={method}>{method}</option>
                    ))}
                  </select>
                </div>
              )}

              <div className="flex items-center gap-2 p-3 bg-indigo-50 rounded-lg border border-indigo-100">
                <input type="checkbox" id="recurring" checked={isRecurring} onChange={(e) => setIsRecurring(e.target.checked)} className="w-4 h-4 text-indigo-600 rounded focus:ring-indigo-500" />
                <label htmlFor="recurring" className="text-sm text-indigo-900 font-medium cursor-pointer">
                  Despesa/Receita fixa: Gerar automaticamente para os próximos 12 meses.
                </label>
              </div>

              <button type="submit" className="w-full flex items-center justify-center gap-2 bg-slate-900 hover:bg-slate-800 text-white py-3 rounded-lg font-medium transition-colors">
                <Plus size={18} /> Adicionar
              </button>
            </form>
          </div>

          {/* GRÁFICO E DISTRIBUIÇÃO */}
          <div className="bg-white rounded-2xl shadow-sm border border-slate-100 p-6 flex flex-col">
            <h2 className="text-lg font-bold text-slate-800 mb-6 border-b pb-2">Distribuição de Gastos</h2>
            <div className="flex-1 flex flex-col items-center justify-center">
              <DonutChart data={expensesByCategory} />
            </div>
            <div className="mt-6 space-y-3 max-h-40 overflow-y-auto pr-2 custom-scrollbar">
              {expensesByCategory.map((item) => (
                <div key={item.name} className="flex items-center justify-between text-sm">
                  <div className="flex items-center gap-2">
                    <span className="w-3 h-3 rounded-full" style={{ backgroundColor: item.color }}></span>
                    <span className="text-slate-600">{item.name}</span>
                  </div>
                  <span className="font-semibold text-slate-800">{formatCurrency(item.value)}</span>
                </div>
              ))}
            </div>
          </div>
        </div>

        {/* LISTA DE TRANSAÇÕES */}
        <div className="bg-white rounded-2xl shadow-sm border border-slate-100 p-6">
          <div className="flex justify-between items-center mb-4 border-b pb-2">
            <h2 className="text-lg font-bold text-slate-800">Transações do Período Selecionado</h2>
            <span className="text-sm bg-slate-100 text-slate-600 px-3 py-1 rounded-full font-medium">{filteredTransactions.length} registros</span>
          </div>
          
          {filteredTransactions.length === 0 ? (
            <div className="text-center py-8 text-slate-400"><p>Nenhuma transação encontrada nestes meses.</p></div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse">
                <thead>
                  <tr className="text-xs uppercase tracking-wider text-slate-500 border-b border-slate-100">
                    <th className="py-3 px-4 font-medium">Status</th>
                    <th className="py-3 px-4 font-medium">Data</th>
                    <th className="py-3 px-4 font-medium">Descrição</th>
                    <th className="py-3 px-4 font-medium">Categoria</th>
                    <th className="py-3 px-4 font-medium">Método</th>
                    <th className="py-3 px-4 font-medium text-right">Valor</th>
                    <th className="py-3 px-4 font-medium text-center">Ações</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {filteredTransactions.map((t) => (
                    <tr key={t.id} className="hover:bg-slate-50 transition-colors">
                      <td className="py-3 px-4">
                        <button onClick={() => handleToggleStatus(t.id, t.status)} className={`flex items-center gap-1.5 px-2.5 py-1 rounded-md text-xs font-bold transition-colors ${t.status === 'paid' ? 'bg-emerald-100 text-emerald-700 hover:bg-emerald-200' : 'bg-orange-100 text-orange-700 hover:bg-orange-200'}`}>
                          {t.status === 'paid' ? <span className="flex items-center gap-1"><CheckCircle size={14}/> Pago</span> : <span className="flex items-center gap-1"><Clock size={14}/> Pendente</span>}
                        </button>
                      </td>
                      <td className="py-3 px-4 text-sm text-slate-500">{new Date(t.date).toLocaleDateString('pt-BR')}</td>
                      <td className="py-3 px-4 text-sm text-slate-800 font-medium">{t.description}</td>
                      <td className="py-3 px-4">
                        <span className="inline-flex items-center px-2.5 py-0.5 rounded-full text-xs font-medium border bg-slate-100 text-slate-700 border-slate-200">{t.category}</span>
                      </td>
                      <td className="py-3 px-4 text-sm text-slate-500">
                        {t.type === 'expense' && t.paymentMethod ? (
                          <span className={`inline-flex items-center gap-1 ${t.paymentMethod === 'Cartão de Crédito' ? 'text-indigo-600 font-medium' : ''}`}>
                            {t.paymentMethod === 'Cartão de Crédito' && <CreditCard size={14}/>}
                            {t.paymentMethod}
                          </span>
                        ) : '-'}
                      </td>
                      <td className={`py-3 px-4 text-sm font-bold text-right ${t.type === 'income' ? 'text-emerald-600' : 'text-slate-800'}`}>
                        {t.type === 'income' ? '+' : '-'}{formatCurrency(t.amount)}
                      </td>
                      <td className="py-3 px-4 text-center">
                        <div className="flex items-center justify-center gap-2">
                          <button onClick={() => setEditingTransaction(t)} className="text-slate-400 hover:text-indigo-600 transition-colors p-1 rounded-md hover:bg-indigo-50" title="Editar valor/data">
                            <Edit2 size={18} />
                          </button>
                          <button onClick={() => handleDeleteTransaction(t.id)} className="text-slate-400 hover:text-red-500 transition-colors p-1 rounded-md hover:bg-red-50" title="Excluir">
                            <Trash2 size={18} />
                          </button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </div>

      {/* MODAL: EDITAR TRANSAÇÃO */}
      {editingTransaction && (
        <div className="fixed inset-0 bg-slate-900/50 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl shadow-xl w-full max-w-md p-6">
            <div className="flex justify-between items-center mb-4 border-b pb-2">
              <h3 className="text-xl font-bold text-slate-800">Editar Transação</h3>
              <button onClick={() => setEditingTransaction(null)} className="text-slate-400 hover:text-slate-600"><X size={24}/></button>
            </div>
            <form onSubmit={handleUpdateTransaction} className="space-y-4">
              <div>
                <label className="block text-sm font-medium text-slate-600 mb-1">Novo Valor</label>
                <input type="number" step="0.01" required value={editingTransaction.amount} 
                  onChange={(e) => setEditingTransaction({...editingTransaction, amount: parseFloat(e.target.value)})} 
                  className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none" />
              </div>
              <div>
                <label className="block text-sm font-medium text-slate-600 mb-1">Nova Data</label>
                <input type="date" required value={editingTransaction.date.split('T')[0]} 
                  onChange={(e) => setEditingTransaction({...editingTransaction, date: new Date(e.target.value).toISOString()})} 
                  className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none" />
              </div>
              <div>
                <label className="block text-sm font-medium text-slate-600 mb-1">Descrição</label>
                <input type="text" value={editingTransaction.description} 
                  onChange={(e) => setEditingTransaction({...editingTransaction, description: e.target.value})} 
                  className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none" />
              </div>
              {editingTransaction.type === 'expense' && (
                <div>
                  <label className="block text-sm font-medium text-slate-600 mb-1">Método de Pagamento</label>
                  <select value={editingTransaction.paymentMethod || 'Pix'} 
                    onChange={(e) => setEditingTransaction({...editingTransaction, paymentMethod: e.target.value})} 
                    className="w-full p-2.5 bg-slate-50 border border-slate-200 rounded-lg focus:ring-2 focus:ring-indigo-500 outline-none">
                    {PAYMENT_METHODS.map(method => (
                      <option key={method} value={method}>{method}</option>
                    ))}
                  </select>
                </div>
              )}
              <button type="submit" className="w-full bg-indigo-600 hover:bg-indigo-700 text-white py-3 rounded-lg font-medium transition-colors">
                Salvar Alterações
              </button>
            </form>
          </div>
        </div>
      )}

      {/* MODAL: GERIR CATEGORIAS */}
      {isCategoryModalOpen && (
        <div className="fixed inset-0 bg-slate-900/50 backdrop-blur-sm z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl shadow-xl w-full max-w-2xl p-6 max-h-[90vh] overflow-y-auto custom-scrollbar">
            <div className="flex justify-between items-center mb-6 border-b pb-2">
              <h3 className="text-xl font-bold text-slate-800">Gerir Categorias</h3>
              <button onClick={() => setIsCategoryModalOpen(false)} className="text-slate-400 hover:text-slate-600"><X size={24}/></button>
            </div>
            
            <div className="grid grid-cols-1 md:grid-cols-2 gap-8">
              {/* Despesas */}
              <div>
                <h4 className="font-bold text-red-600 mb-4 flex items-center gap-2"><TrendingDown size={18}/> Despesas</h4>
                <div className="space-y-2 mb-4">
                  {expenseCategories.map(cat => (
                    <div key={cat} className="flex justify-between items-center bg-slate-50 p-2 rounded-lg border border-slate-100">
                      <div className="flex items-center gap-2">
                        <span className="w-3 h-3 rounded-full" style={{ backgroundColor: getCategoryColor(cat) }}></span>
                        <span className="text-sm font-medium">{cat}</span>
                      </div>
                      <button onClick={() => {
                        const newCats = expenseCategories.filter(c => c !== cat);
                        setExpenseCategories(newCats);
                        savePreferences(incomeCategories, newCats);
                      }} className="text-slate-400 hover:text-red-500 p-1"><Trash2 size={16}/></button>
                    </div>
                  ))}
                </div>
                <form onSubmit={(e) => { 
                  e.preventDefault(); 
                  const val = e.target.cat.value; 
                  if(val && !expenseCategories.includes(val)) {
                    const newCats = [...expenseCategories, val];
                    setExpenseCategories(newCats);
                    savePreferences(incomeCategories, newCats);
                  }
                  e.target.reset(); 
                }} className="flex gap-2">
                  <input name="cat" placeholder="Nova despesa..." className="flex-1 p-2 bg-white border border-slate-300 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 outline-none" />
                  <button type="submit" className="bg-slate-900 text-white px-3 py-2 rounded-lg hover:bg-slate-800"><Plus size={18}/></button>
                </form>
              </div>

              {/* Receitas */}
              <div>
                <h4 className="font-bold text-emerald-600 mb-4 flex items-center gap-2"><TrendingUp size={18}/> Receitas</h4>
                <div className="space-y-2 mb-4">
                  {incomeCategories.map(cat => (
                    <div key={cat} className="flex justify-between items-center bg-slate-50 p-2 rounded-lg border border-slate-100">
                      <span className="text-sm font-medium">{cat}</span>
                      <button onClick={() => {
                        const newCats = incomeCategories.filter(c => c !== cat);
                        setIncomeCategories(newCats);
                        savePreferences(newCats, expenseCategories);
                      }} className="text-slate-400 hover:text-red-500 p-1"><Trash2 size={16}/></button>
                    </div>
                  ))}
                </div>
                <form onSubmit={(e) => { 
                  e.preventDefault(); 
                  const val = e.target.cat.value; 
                  if(val && !incomeCategories.includes(val)) {
                    const newCats = [...incomeCategories, val];
                    setIncomeCategories(newCats);
                    savePreferences(newCats, expenseCategories);
                  }
                  e.target.reset(); 
                }} className="flex gap-2">
                  <input name="cat" placeholder="Nova receita..." className="flex-1 p-2 bg-white border border-slate-300 rounded-lg text-sm focus:ring-2 focus:ring-indigo-500 outline-none" />
                  <button type="submit" className="bg-slate-900 text-white px-3 py-2 rounded-lg hover:bg-slate-800"><Plus size={18}/></button>
                </form>
              </div>
            </div>
          </div>
        </div>
      )}

      <style dangerouslySetInnerHTML={{__html: `
        .custom-scrollbar::-webkit-scrollbar { width: 4px; }
        .custom-scrollbar::-webkit-scrollbar-track { background: #f1f5f9; border-radius: 4px; }
        .custom-scrollbar::-webkit-scrollbar-thumb { background: #cbd5e1; border-radius: 4px; }
        .custom-scrollbar::-webkit-scrollbar-thumb:hover { background: #94a3b8; }
      `}} />
    </div>
  );
}
